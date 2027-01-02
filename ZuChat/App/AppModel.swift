import SwiftUI
import ZuChatCore

enum Route: Hashable {
    case statistics, settings
    case openRouter, models, titlePrompt, memoryPrompt
    case assistants, assistant(ID), instructions(ID), memory(ID), tools(ID), advanced(ID)
    case memoryFile(bank: ID, path: String?)
    case appearance, codeBlocks, chats
    case backup, autoBackup, storage, files, about
}

extension Route {
    /// The assistant that a page belongs to
    var owner: ID? {
        switch self {
        case .assistant(let id), .instructions(let id), .memory(let id), .tools(let id), .advanced(let id), .memoryFile(let id, _): id
        default: nil
        }
    }
}

/// What is on screen
@MainActor @Observable final class AppModel {
    let engine: Engine
    var session: Session {
        didSet {
            if session !== oldValue {
                keepPlace(in: oldValue)
                credit.opened(session, after: oldValue)
                // Over a chat with messages they would only be in the way
                farewell = oldValue.isTemporary && session.chat.nodes.isEmpty && scroll?.chatID == oldValue.id ? scroll?.motion?.stage?.leaves() : nil
            }
            drawCurtain()
        }
    }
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
    /// The first open is on screen, which happens once
    private(set) var isWelcoming = false
    let connection = Connection()
    let backups: AutoBackups
    let lock: Lock
    let credit: Credit
    var phase = ScenePhase.active {
        didSet {
            #if DEBUG
            if phase != oldValue { Demo.step("\(phase)") }
            #endif
            lock.phase = phase
            drawCurtain()
        }
    }
    @ObservationIgnored private let window = CurtainWindow()
    /// Chats that were just deleted and can come back
    private(set) var undo: Int?
    @ObservationIgnored private var undoing: Task<Void, Never>?
    @ObservationIgnored private var drafts = Drafts()
    private var places = Places.load() { didSet { if places != oldValue { places.save() } } }
    /// The one on screen
    @ObservationIgnored weak var scroll: ChatScroll?
    /// Of the temporary chat that was just closed
    @ObservationIgnored var farewell: Farewell?
    /// Typed in new chats of private assistants before the app was started, until these are opened
    @ObservationIgnored private var waiting: [ID: String] = [:]
    @ObservationIgnored private var wasLeft = false
    @ObservationIgnored private let background: BackgroundReplies
    @ObservationIgnored private var deleting = UIBackgroundTaskIdentifier.invalid

    init(_ engine: Engine) {
        self.engine = engine
        background = BackgroundReplies(engine)
        backups = AutoBackups(engine)
        lock = Lock(engine)
        credit = Credit(engine)
        var drafts = Drafts.load()
        let expired = engine.deleteExpired()
        drafts.forget(expired)
        // On the assistant that was chosen for it, or back to the one something was typed for. Never on a private one.
        let typed = drafts.new == nil ? nil : engine.settings.assistants.first { $0.id == drafts.newIn && !$0.isPrivate }
        let start = (typed ?? engine.settings.startAssistant).id
        if engine.settings.assistantID != start { engine.settings.assistantID = start }
        session = engine.newChat()
        UserDefaults.standard.set(launches + 1, forKey: "launches")
        background.onOpen = { [weak self] id in Task { await self?.open(id) } }
        WebSheet.onClose = { [credit] in Task { await credit.update(now: true) } }
        lock.onRefused = { [weak self] in self?.fallBack() ?? false }
        Clipboard.staysHere = { [weak self] in self?.isPrivate ?? false }
        background.onEnd = { [weak self] in self?.finished($0, failed: $1) }
        credit.chat = { [weak self] in self?.session.id ?? "" }
        engine.onDeleted = { [weak self] in self?.forget($0) }
        engine.onDeleteFailed = { [weak self] in self?.say("“\($0.title)” could not be deleted: \($1.localizedDescription)") }
        self.drafts = drafts
        forget(expired)
        waiting = drafts.held ?? [:]
        if let id = drafts.open, drafts.texts[id] != nil {
            // Back to the message that was being written
            Task {
                guard let chat = await engine.open(id)?.chat else { return }
                if engine.settings.isPrivate(chat.assistantID) { engine.close(except: session.id) } else { await open(id) }
            }
        } else if let text = drafts.new {
            session.draft = text
        } else if !newChatOnLaunch, let last = engine.chats.max(by: { $0.updatedAt < $1.updatedAt }) { Task { await open(last.id) } }
        // Everyone else has a key or chats
        if engine.settings.isWelcomed == nil { engine.settings.isWelcomed = !engine.settings.apiKey.isBlank || (try? engine.store.count("ConversationEntity")) != 0 }
        isWelcoming = engine.settings.isWelcomed == false
        Task { await engine.memory.resume() }
        // Some may have been on their way out when the app ended
        finishDeleting()
        Task { [weak self] in
            while let self {
                if phase == .active { deleteOldChats(withOpen: false) }
                try? await Task.sleep(for: .seconds(60))
            }
        }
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
        if session.quote == nil { session.quote = drafts.quotes?[session.id] }
        if session.draft.isEmpty, !session.isSaved, !session.isTemporary, let text = waiting.removeValue(forKey: session.chat.assistantID) { session.draft = text }
        self.session = session
        engine.close(except: session.id)
    }

    // MARK: Where a chat opens

    /// At a reply that came in the meantime, or where the chat was being read. nil is its end.
    func start(of session: Session) -> Place? {
        guard !session.isRunning, target == nil else { return nil }
        return [places.unread[session.id].map(Place.top), places.read[session.id]].compactMap { $0 }.first { place in session.chat.nodes.contains { $0.id == place.row } }
    }

    /// A reply came that was not seen yet
    func isUnread(_ id: ID) -> Bool { places.unread[id] != nil }

    /// It is on screen
    func opened(_ session: Session) { places.unread[session.id] = nil }

    private func keepPlace(in session: Session) {
        guard session.isSaved, let scroll, scroll.chatID == session.id, scroll.isReady else { return }
        places.read[session.id] = scroll.place
    }

    private func finished(_ session: Session, failed: Bool) {
        credit.spent()
        // The one that was just written, which can be any in the chat
        guard !failed, session.isSaved, session.id != self.session.id,
              let reply = session.chat.nodes.last(where: { $0.message.role == .assistant && !$0.message.isCheckpoint && ($0.message.finishedAt ?? .distantPast).timeIntervalSinceNow > -5 }) else { return }
        places.unread[session.id] = reply.id
    }

    /// These chats are gone
    private func forget(_ ids: some Sequence<ID>) {
        drafts.forget(ids)
        var left = places
        for id in ids { (left.read[id], left.unread[id]) = (nil, nil) }
        places = left
    }

    // MARK: Private assistants

    /// The assistants of the chat and of the list
    private var here: [ID] { [session.chat.assistantID, engine.settings.assistantID] }

    /// Something of a private assistant is on screen, or being written
    var isPrivate: Bool {
        (here + path.compactMap(\.owner)).contains { engine.settings.isPrivate($0) }
            || engine.sessions.values.contains { $0.isRunning && engine.settings.isPrivate($0.chat.assistantID) }
    }

    var curtain: Curtain? {
        if let id = lock.curtained { return Curtain(locked: id, isWanted: lock.isWanted) }
        if let id = here.first(where: { lock.isLocked($0) }) { return Curtain(locked: id) }
        // A page that was never open was tapped just now, and has nothing to hide yet
        if let id = path.compactMap(\.owner).first(where: { lock.isLocked($0) }) { return Curtain(locked: id, isWanted: !lock.expired.contains(id)) }
        // Face ID itself takes the app aside for a moment
        let isAside = phase == .background || phase == .inactive && !lock.isAsking
        return isAside && isPrivate ? Curtain() : nil
    }

    func drawCurtain() { window.show(curtain, in: self) }

    /// There is something else to show than what is locked
    var canFallBack: Bool { !here.contains { lock.isLocked($0) } || !lock.isLocked(engine.settings.startAssistant.id) }

    /// Face ID said no to what is on screen. Pages go back to where they were opened from, and a chat makes way for a new one with the default assistant.
    private func fallBack() -> Bool {
        guard canFallBack else { return false }
        lock.forgetExpired()
        guard here.contains(where: { lock.isLocked($0) }) else {
            path = Array(path.prefix { !lock.isLocked($0.owner) })
            return true
        }
        let old = session
        // What was typed in a new chat is there again when its assistant is opened
        if !old.isSaved, !old.isTemporary, engine.settings.isPrivate(old.chat.assistantID) {
            waiting[old.chat.assistantID] = old.draft.nonBlank
            old.draft = ""
        }
        #if DEBUG
        Demo.step("falls back")
        #endif
        engine.settings.assistantID = engine.settings.startAssistant.id
        folder = nil
        show(engine.newChat())
        return true
    }

    /// Those of private assistants whose time is up. The one that is being read stays until the app is left.
    func deleteOldChats(withOpen: Bool) {
        let open = session, wasSaved = open.isSaved
        forget(engine.deleteExpired(except: withOpen ? nil : open.id))
        if wasSaved, engine.sessions[open.id] == nil {
            if editing != nil { endEditing() }
            session = engine.newChat(folder: folder)
        }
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
        guard session.draft.nonBlank != nil || !session.attachments.isEmpty else { return }
        let text = session.quote.map { Markdown.quoting($0, session.draft) } ?? session.draft
        let parts = (text.nonBlank.map { [Part.text($0)] } ?? []) + session.attachments
        session.draft = ""
        session.attachments = []
        session.quote = nil
        drafts.forget([session.id])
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
        #if DEBUG
        Demo.step("selects")
        #endif
        engine.settings.assistantID = id
        folder = nil
        // The list stays open, as the next step is to choose one of its chats
        if newChatOnLaunch { show(engine.newChat(), keepsDrawer: true) } else if let last = engine.chats.max(by: { $0.updatedAt < $1.updatedAt }) {
            Task { await open(last.id, keepsDrawer: true) }
        } else { show(engine.newChat(), keepsDrawer: true) }
    }

    /// It is gone at once, and its chats, files and memories follow in the background
    func deleteAssistant(_ id: ID) {
        let isHere = here.contains(id)
        if isHere, editing != nil { endEditing() }
        engine.deleteAssistant(id)
        guard !engine.settings.assistants.contains(where: { $0.id == id }) else { return }
        waiting[id] = nil
        if isHere {
            folder = nil
            session = engine.newChat()
        }
        finishDeleting()
    }

    /// Asks iOS for a little time should the app be left meanwhile. What is not done by then is done at the next launch.
    private func finishDeleting() {
        guard !engine.leavingIDs.isEmpty, deleting == .invalid else { return }
        deleting = UIApplication.shared.beginBackgroundTask { [weak self] in MainActor.assumeIsolated { self?.endDeleting() } }
        Task {
            await engine.finishDeleting()
            endDeleting()
        }
    }

    private func endDeleting() {
        guard deleting != .invalid else { return }
        UIApplication.shared.endBackgroundTask(deleting)
        deleting = .invalid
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
        forget(engine.removed)
        engine.emptyBin()
        withAnimation(.snappy) { undo = nil }
    }

    /// Something did not work
    func say(_ text: String) { problem = text }

    /// Something worked, which can be seen anyway or needs no words
    func confirm() { UINotificationFeedbackGenerator().notificationOccurred(.success) }

    /// Into a new chat, with the model that was chosen
    func endWelcome() {
        engine.settings.isWelcomed = true
        session = engine.newChat()
        withAnimation(.smooth) { isWelcoming = false }
    }

    @discardableResult func restore(_ url: URL, _ contents: Store.BackupContents = .init()) async throws -> Store.Restored {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        let result = try await engine.restore(url, contents)
        restored(result.launches)
        return result
    }

    /// Reloads everything after a backup was restored
    private func restored(_ launches: Int?) {
        if let launches { UserDefaults.standard.set(max(launches, self.launches), forKey: "launches") }
        folder = nil
        undoing?.cancel()
        undo = nil
        engine.settings.isWelcomed = true
        engine.settings.assistantID = engine.settings.startAssistant.id
        session = engine.newChat()
        places = Places()
        Task { await credit.update() }
    }

    /// Keeps what was typed but not sent, in case iOS ends the app. Nothing of a temporary chat.
    func saveDrafts() {
        guard editing == nil else { return }
        for other in engine.sessions.values where other.isSaved {
            drafts.texts[other.id] = other.draft.nonBlank
            var quotes = drafts.quotes ?? [:]
            quotes[other.id] = other.quote
            drafts.quotes = quotes
        }
        let assistant = session.chat.assistantID, isNew = !session.isSaved && !session.isTemporary, isPrivate = engine.settings.isPrivate(assistant)
        drafts.new = isNew && !isPrivate ? session.draft.nonBlank : nil
        drafts.newIn = drafts.new == nil ? nil : assistant
        var held = waiting
        if isNew, isPrivate { held[assistant] = session.draft.nonBlank }
        drafts.held = held
        drafts.open = session.isSaved && session.draft.nonBlank != nil ? session.id : nil
        drafts.save()
    }

    /// Saves everything before iOS may end the app
    func left() {
        wasLeft = true
        lock.leave()
        emptyBin()
        saveDrafts()
        keepPlace(in: session)
        engine.saveAll()
        CrashReport.settled()
    }

    func cameBack() {
        lock.comeBack()
        if wasLeft { deleteOldChats(withOpen: true) }
        wasLeft = false
    }
}

/// Messages that were typed but not sent
struct Drafts: Codable, Equatable {
    /// By chat
    var texts: [ID: String] = [:]
    /// What the message is about, by chat
    var quotes: [ID: String]?
    /// In a chat that has no messages yet
    var new: String?
    /// The assistant of that chat
    var newIn: ID?
    /// The same for private assistants, which are not opened by themselves
    var held: [ID: String]?
    /// The chat on screen, if something was typed in it
    var open: ID?

    mutating func forget(_ ids: some Sequence<ID>) {
        for id in ids {
            texts[id] = nil
            quotes?[id] = nil
        }
    }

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
