import SwiftUI
import ZuChatCore

enum Route: Hashable {
    case history, search, statistics, settings
    case preferences, theme, notifications, general, interface
    case assistants, assistant(ID), basics(ID), prompts(ID), memory(ID), tools(ID)
    case memoryFile(bank: ID, path: String?)
    case models, providers, provider(ID)
    case backup, files, about
}

/// What is on screen
@MainActor @Observable final class AppModel {
    let engine: Engine
    var session: Session
    var path: [Route] = []
    var isDrawerOpen = false
    /// The folder shown in the drawer. New chats go into it.
    var folder: ID?
    /// The message to show when the chat opens, from a search
    var target: ID?
    /// The message being edited in the message box
    var editing: ID?
    var toast: String?
    @ObservationIgnored private let background: BackgroundReplies

    init(_ engine: Engine) {
        self.engine = engine
        background = BackgroundReplies(engine)
        session = engine.newChat()
        UserDefaults.standard.set(launches + 1, forKey: "launches")
        background.onOpen = { [weak self] id in Task { await self?.open(id) } }
        if !newChatOnLaunch, let last = engine.chats.max(by: { $0.updatedAt < $1.updatedAt }) { Task { await open(last.id) } }
        Task {
            // Pictures dropped by a crash or an unsent draft
            await engine.memory.resume()
        }
    }

    var launches: Int { UserDefaults.standard.integer(forKey: "launches") }
    var newChatOnLaunch: Bool { UserDefaults.standard.object(forKey: "newChatOnLaunch") as? Bool ?? true }

    func newChat() {
        show(engine.newChat(folder: folder))
    }

    func open(_ id: ID, at message: ID? = nil) async {
        guard let session = await engine.open(id) else { return }
        target = message
        show(session)
        if session.chat.assistantID != engine.settings.assistantID { engine.settings.assistantID = session.chat.assistantID }
    }

    func show(_ session: Session) {
        editing = nil
        path = []
        withAnimation(.smooth(duration: 0.3)) { isDrawerOpen = false }
        self.session = session
        engine.close(except: session.id)
    }

    func select(assistant id: ID) {
        engine.settings.assistantID = id
        folder = nil
        if newChatOnLaunch { newChat() } else if let last = engine.chats.max(by: { $0.updatedAt < $1.updatedAt }) {
            Task { await open(last.id) }
        } else { newChat() }
    }

    func deleteChat(_ id: ID) {
        engine.deleteChat(id)
        if id == session.id { show(engine.newChat(folder: folder)) }
    }

    func say(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if toast == text { withAnimation { toast = nil } }
        }
    }

    /// Reloads everything after a backup was restored
    func restored(_ launches: Int?) {
        if let launches { UserDefaults.standard.set(max(launches, self.launches), forKey: "launches") }
        folder = nil
        session = engine.newChat()
    }

    /// Saves everything before iOS may end the app
    func left() {
        engine.saveAll()
        CrashReport.settled()
    }
}

extension Engine {
    /// A binding to one assistant or provider in the settings
    func binding(assistant id: ID) -> Binding<Assistant> {
        Binding { self.settings.assistant(id) } set: { self.settings.update($0) }
    }

    func binding(provider id: ID) -> Binding<Provider> {
        Binding { self.settings.providers.first { $0.id == id } ?? Provider(.openai, name: "") } set: { self.settings.update($0) }
    }
}
