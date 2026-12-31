import SwiftUI
import ZuChatCore

enum Route: Hashable {
    case statistics, settings
    case openRouter, models, titlePrompt
    case assistants, assistant(ID), instructions(ID), memory(ID), tools(ID), advanced(ID)
    case memoryFile(bank: ID, path: String?)
    case appearance, codeBlocks, chats
    case backup, autoBackup, storage, files, about
}

/// What is on screen
@MainActor @Observable final class AppModel {
    let engine: Engine
    var session: Session
    var path: [Route] = []
    var isDrawerOpen = false
    /// A finger moves the chat over its list
    var isSliding = false
    /// The folder shown in the drawer. New chats go into it.
    var folder: ID?
    /// The message to show when the chat opens, from a search
    var target: ID?
    /// The message being edited in the message box
    private(set) var editing: Message?
    var editedReasoning: String?
    /// Shown as an alert
    var problem: String?
    let peek = TimePeek()
    let connection = Connection()
    let backups: AutoBackups
    /// Chats that were just deleted and can come back
    private(set) var undo: Int?
    @ObservationIgnored private var undoing: Task<Void, Never>?
    @ObservationIgnored private var drafts = Drafts()
    @ObservationIgnored private let background: BackgroundReplies

    init(_ engine: Engine) {
        self.engine = engine
        background = BackgroundReplies(engine)
        backups = AutoBackups(engine)
        session = engine.newChat()
        UserDefaults.standard.set(launches + 1, forKey: "launches")
        background.onOpen = { [weak self] id in Task { await self?.open(id) } }
        drafts = Drafts.load()
        if let id = drafts.open, drafts.texts[id] != nil {
            // Back to the message that was being written
            Task { await open(id) }
        } else if let text = drafts.new {
            session.draft = text
        } else if !newChatOnLaunch, let last = engine.chats.max(by: { $0.updatedAt < $1.updatedAt }) { Task { await open(last.id) } }
        Task { await engine.memory.resume() }
    }

    var launches: Int { UserDefaults.standard.integer(forKey: "launches") }
    var newChatOnLaunch: Bool { UserDefaults.standard.object(forKey: "newChatOnLaunch") as? Bool ?? true }

    func newChat() {
        show(engine.newChat(folder: folder))
    }

    /// Takes along what was typed in a new chat, as the ghost may be thought of only then
    func newTemporaryChat() {
        if editing != nil { endEditing() }
        let old = session, new = engine.newChat(folder: folder, temporary: true)
        if !old.isSaved {
            (new.draft, new.attachments) = (old.draft, old.attachments)
            (old.draft, old.attachments) = ("", [])
        }
        show(new)
    }

    func open(_ id: ID, at message: ID? = nil, keepsDrawer: Bool = false) async {
        guard let session = await engine.open(id) else { return }
        target = message
        show(session, keepsDrawer: keepsDrawer)
        if session.chat.assistantID != engine.settings.assistantID { engine.settings.assistantID = session.chat.assistantID }
    }

    func show(_ session: Session, keepsDrawer: Bool = false) {
        if editing != nil { endEditing() }
        path = []
        if !keepsDrawer { isDrawerOpen = false }
        if session.draft.isEmpty, let text = drafts.texts[session.id] { session.draft = text }
        self.session = session
        engine.close(except: session.id)
    }

    // MARK: The message box

    func edit(_ message: Message) {
        editing = message
        editedReasoning = message.editableReasoning
        session.draft = message.editableText
        session.attachments = message.attachments
    }

    func endEditing() {
        editing = nil
        editedReasoning = nil
        session.draft = ""
        session.attachments = []
    }

    func send(reply: Bool) {
        let session = session
        if let editing {
            engine.edit(editing.id, editing.edited(text: session.draft, attachments: session.attachments, reasoning: editedReasoning), in: session)
            return endEditing()
        }
        let text = session.draft.nonBlank.map { [Part.text($0)] } ?? []
        let parts = text + session.attachments
        guard !parts.isEmpty else { return }
        session.draft = ""
        session.attachments = []
        engine.send(parts, in: session, reply: reply)
    }

    /// Takes a file out of the message box, and deletes it unless a message still has it
    func detach(_ part: Part) {
        session.attachments.removeAll { $0 == part }
        guard let url = part.url, editing?.attachments.contains(part) != true else { return }
        engine.store.files.delete(url)
    }

    // MARK: Chats

    func select(assistant id: ID) {
        engine.settings.assistantID = id
        folder = nil
        // The list stays open, as the next step is to choose one of its chats
        if newChatOnLaunch { show(engine.newChat(), keepsDrawer: true) } else if let last = engine.chats.max(by: { $0.updatedAt < $1.updatedAt }) {
            Task { await open(last.id, keepsDrawer: true) }
        } else { show(engine.newChat(), keepsDrawer: true) }
    }

    /// Deletes chats from a list, which stays open. For a few seconds they can come back.
    func remove(_ ids: [ID]) {
        engine.remove(ids)
        if ids.contains(session.id) { session = engine.newChat(folder: folder) }
        withAnimation(.snappy) { undo = engine.removed.count }
        undoing?.cancel()
        undoing = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { emptyBin() }
        }
    }

    func undoRemoving() {
        undoing?.cancel()
        withAnimation(.snappy) {
            engine.restoreRemoved()
            undo = nil
        }
    }

    private func emptyBin() {
        undoing?.cancel()
        engine.removed.forEach { drafts.texts[$0] = nil }
        engine.emptyBin()
        withAnimation(.snappy) { undo = nil }
    }

    /// Something did not work
    func say(_ text: String) { problem = text }

    /// Something worked, which can be seen anyway or needs no words
    func confirm() { UINotificationFeedbackGenerator().notificationOccurred(.success) }

    /// Reloads everything after a backup was restored
    func restored(_ launches: Int?) {
        if let launches { UserDefaults.standard.set(max(launches, self.launches), forKey: "launches") }
        folder = nil
        undoing?.cancel()
        undo = nil
        session = engine.newChat()
    }

    /// Keeps what was typed but not sent, in case iOS ends the app. Nothing of a temporary chat.
    func saveDrafts() {
        guard editing == nil else { return }
        for other in engine.sessions.values where other.isSaved { drafts.texts[other.id] = other.draft.nonBlank }
        drafts.new = session.isSaved || session.isTemporary ? nil : session.draft.nonBlank
        drafts.open = session.isSaved && session.draft.nonBlank != nil ? session.id : nil
        drafts.save()
    }

    /// Saves everything before iOS may end the app
    func left() {
        emptyBin()
        saveDrafts()
        engine.saveAll()
        CrashReport.settled()
    }
}

/// Messages that were typed but not sent
struct Drafts: Codable, Equatable {
    /// By chat
    var texts: [ID: String] = [:]
    /// In a chat that has no messages yet
    var new: String?
    /// The chat on screen, if something was typed in it
    var open: ID?

    private static var url: URL { Launch.folder.appending(path: CommandLine.arguments.contains("--demo") ? "demo-drafts.json" : "drafts.json") }

    static func load() -> Drafts {
        #if DEBUG
        if CommandLine.arguments.contains("--demo"), !CommandLine.arguments.contains("--keep") { try? FileManager.default.removeItem(at: url) }
        #endif
        return (try? JSONDecoder().decode(Drafts.self, from: Data(contentsOf: url))) ?? Drafts()
    }

    func save() {
        try? FileManager.default.createDirectory(at: Launch.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
    }
}

extension Engine {
    /// A binding to one assistant in the settings
    func binding(assistant id: ID) -> Binding<Assistant> {
        Binding { self.settings.assistant(id) } set: { self.settings.update($0) }
    }
}
