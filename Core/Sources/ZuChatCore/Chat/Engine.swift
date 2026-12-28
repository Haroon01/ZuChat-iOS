import Foundation
import Observation

/// One open chat
@MainActor @Observable public final class Session: Identifiable {
    public nonisolated let id: ID
    public internal(set) var chat: Chat
    /// Shown while waiting: retries, summaries
    public internal(set) var status: String?
    public internal(set) var startedAt: Date?
    /// The message being written
    public internal(set) var replyID: ID?
    public internal(set) var isCompressing = false
    public var isRunning: Bool { startedAt != nil }
    /// What is in the message box, kept while moving between chats
    public var draft = ""
    public var attachments: [Part] = []

    @ObservationIgnored var task: Task<Void, Never>?
    @ObservationIgnored var saved: Chat?
    @ObservationIgnored var lastSave = Date.distantPast
    @ObservationIgnored var compressedReply: ID?

    init(_ chat: Chat, saved: Chat? = nil) {
        id = chat.id
        self.chat = chat
        self.saved = saved
    }

    public var isSaved: Bool { saved != nil }
}

public struct Failure: Identifiable, Sendable, Hashable {
    public let id = newID()
    public var title: String
    public var message: String
    public var chatID: ID?
}

/// The app without its screens: settings, open chats, and everything that can be done to them
@MainActor @Observable public final class Engine {
    public var settings: Settings { didSet { if settings != oldValue { settingsChanged(oldValue) } } }
    public private(set) var chats: [ChatSummary] = []
    public private(set) var folders: [Folder] = []
    /// Deleted by the user but still there, so that they can come back
    public private(set) var removed: Set<ID> = []
    public private(set) var failures: [Failure] = []
    public private(set) var sessions: [ID: Session] = [:]
    private(set) var priceList = PriceList()

    public let store: Store
    public let memory: MemoryKeeper
    @ObservationIgnored public let device: Device
    @ObservationIgnored public let transport: any Transport
    /// Called when replies start and end, to keep the app awake and to notify
    @ObservationIgnored public var onStart: (Session) -> Void = { _ in }
    @ObservationIgnored public var onProgress: (Session) -> Void = { _ in }
    @ObservationIgnored public var onEnd: (Session, _ failed: Bool) -> Void = { _, _ in }
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    public init(store: Store, device: Device = Device(), transport: any Transport = URLSessionTransport()) throws {
        self.store = store
        self.device = device
        self.transport = transport
        let settings = try store.loadSettings()
        self.settings = settings
        let box = Box()
        memory = MemoryKeeper(Consolidator(store: store, device: device, transport: transport)) { box.engine?.settings ?? settings }
        box.engine = self
        reload()
    }

    @MainActor private final class Box { weak var engine: Engine? }

    /// Reads what models cost, for those who use OpenRouter
    public func loadPrices() async {
        guard settings.providers.contains(where: { $0.enabled && $0.host == "openrouter.ai" }) else { return }
        let file = store.files.root.deletingLastPathComponent().appending(path: "prices.json")
        if priceList.prices.isEmpty, let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(PriceList.self, from: data) { priceList = saved }
        guard priceList.date.timeIntervalSinceNow < -86400, let json = try? await transport.json(HTTPRequest(PriceList.url)) else { return }
        let new = PriceList(json: json)
        guard !new.prices.isEmpty else { return }
        priceList = new
        try? JSONEncoder().encode(new).write(to: file, options: .atomic)
    }

    // MARK: Settings

    private func settingsChanged(_ old: Settings) {
        if settings.assistantID != old.assistantID { reload() }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.saveSettings() }
        }
    }

    public func saveSettings() {
        saveTask?.cancel()
        attempt("Failed to save settings") { try store.save(settings) }
    }

    /// Writes everything that is only in memory, before iOS may end the app
    public func saveAll() {
        saveSettings()
        for session in sessions.values where session.isSaved { save(session) }
    }

    // MARK: Lists

    public func reload() {
        attempt("Failed to load chats") {
            chats = try store.chats(of: settings.assistantID).filter { !removed.contains($0.id) }
            folders = try store.folders(of: settings.assistantID)
        }
    }

    private func attempt(_ title: String, _ chatID: ID? = nil, _ work: () throws -> Void) {
        do { try work() } catch { report(error, title, chatID) }
    }

    public func report(_ error: any Error, _ title: String, _ chatID: ID? = nil) {
        failures.append(Failure(title: title, message: error.localizedDescription, chatID: chatID))
    }

    public func dismiss(_ failure: Failure) { failures.removeAll { $0.id == failure.id } }

    // MARK: Opening

    public func newChat(folder: ID? = nil) -> Session {
        let assistant = settings.assistant
        var chat = Chat(assistantID: assistant.id, folderID: folder)
        chat.nodes = assistant.presets.map { preset in
            var message = preset
            message.id = newID()
            message.createdAt = .now
            return Node(message)
        }
        let session = Session(chat)
        sessions[chat.id] = session
        return session
    }

    public func open(_ id: ID) async -> Session? {
        if let session = sessions[id] { return session }
        guard let chat = await background({ [store] in try store.chat(id) }) ?? nil else { return nil }
        if let session = sessions[id] { return session }
        let session = Session(chat, saved: chat)
        sessions[id] = session
        return session
    }

    /// Lets go of chats that are not on screen and have nothing running
    public func close(except id: ID?) {
        for session in sessions.values where session.id != id && !session.isRunning && session.draft.isEmpty && session.attachments.isEmpty {
            sessions[session.id] = nil
        }
    }

    // MARK: Saving

    private func save(_ session: Session, touch: Bool = false) {
        if touch { session.chat.updatedAt = .now }
        settings.bind(&session.chat)
        guard session.chat != session.saved else { return }
        attempt("Failed to save the chat", session.id) {
            let removed = (session.saved?.files ?? []).subtracting(session.chat.files)
            try store.save(session.chat, replacing: session.saved)
            session.saved = session.chat
            session.lastSave = .now
            try store.deleteUnused(removed)
        }
        reload()
    }

    /// Changes a chat and saves it if it has been saved before
    private func change(_ session: Session, touch: Bool = false, _ edit: (inout Chat) -> Void) {
        edit(&session.chat)
        if session.isSaved { save(session, touch: touch) }
    }

    // MARK: Replies

    public func send(_ parts: [Part], in session: Session, reply: Bool = true) {
        guard !session.isRunning, parts.contains(where: \.isUserContent) else { return }
        session.chat.cancelUnfinishedTools()
        session.chat.nodes.append(Node(Message(role: .user, parts: cleaned(parts, session.chat))))
        save(session, touch: true)
        if reply { start(session) }
    }

    private func cleaned(_ parts: [Part], _ chat: Chat) -> [Part] {
        let rules = settings.assistant(chat.assistantID).regexes
        return parts.map { part in
            var part = part
            if let text = part.text { part.kind = .text(text.applying(rules, to: .user, visual: false)) }
            return part
        }
    }

    /// For a user message, answers it again and drops what follows; for a reply, adds another version
    public func regenerate(_ messageID: ID, in session: Session) {
        guard !session.isRunning, let index = session.chat.nodeIndex(of: messageID) else { return }
        if session.chat.nodes[index].message.role == .user {
            session.chat.nodes.removeLast(session.chat.nodes.count - index - 1)
            save(session)
            start(session)
        } else {
            start(session, regenerating: session.chat.nodes[index].id)
        }
    }

    public func decide(_ approval: Approval, tool id: ID, in session: Session) {
        guard !session.isRunning, session.chat.setApproval(approval, tool: id) else { return }
        save(session)
        if !session.chat.isAwaitingApproval { start(session) }
    }

    public func stop(_ session: Session) { session.task?.cancel() }

    private func start(_ session: Session, regenerating nodeID: ID? = nil) {
        begin(session) { [weak self] in try await self?.runTurn(session, regenerating: nodeID) }
    }

    private func begin(_ session: Session, _ work: @escaping @MainActor () async throws -> Void) {
        session.startedAt = .now
        session.replyID = nil
        onStart(session)
        session.task = Task {
            var failed = false
            do {
                try await work()
            } catch {
                let cancelled = error is CancellationError || Task.isCancelled
                failed = !cancelled
                if !cancelled { report(error, session.isCompressing ? "Failed to compress the chat" : "Failed to get a reply", session.id) }
            }
            if Task.isCancelled { session.chat.cancelUnfinishedTools() }
            finishMessages(session)
            session.status = nil
            session.startedAt = nil
            session.replyID = nil
            session.isCompressing = false
            session.task = nil
            if session.isSaved { save(session, touch: true) }
            onEnd(session, failed)
        }
    }

    /// Closes thinking left open by an interrupted reply, and drops replies with nothing in them
    private func finishMessages(_ session: Session) {
        guard let id = session.replyID, let index = session.chat.nodeIndex(of: id),
              var message = session.chat.nodes[index].messages.first(where: { $0.id == id }) else { return }
        if message.isEmpty {
            session.chat.delete(id)
        } else {
            message.finishReasoning()
            message.finishedAt = message.finishedAt ?? .now
            session.chat.upsert(message, in: session.chat.nodes[index].id)
        }
    }

    private func runTurn(_ session: Session, regenerating nodeID: ID?) async throws {
        settings.bind(&session.chat)
        let end = nodeID.flatMap { id in session.chat.nodes.firstIndex { $0.id == id } }
        session.chat.dropBrokenToolCalls(before: end)
        let turn = try Turn(settings, session.chat, store, device, transport)
        // Summaries go at the end of a chat, so a reply in the middle cannot make one
        let canCompress = nodeID == nil || session.chat.nodes.last?.id == nodeID
        var target = nodeID
        var justCompressed = false
        while true {
            let nodes = session.chat.nodes
            var history = session.chat.messages
            var replyNode = target ?? newID()
            if let target, let index = nodes.firstIndex(where: { $0.id == target }) { history.removeLast(nodes.count - index) }
            if history.last?.role == .assistant { replyNode = nodes[history.count - 1].id }

            let started = Date.now
            var agent = Agent(
                client: turn.client, parameters: turn.parameters,
                prepare: { turn.request($0) },
                polish: { turn.polish($0, finished: $1, startedAt: started) },
                record: { turn.record($0, for: .chat) },
                update: { [replyNode] message in await self.show(message, in: replyNode, session) }
            )
            agent.status = { text in await MainActor.run { if session.status != text { session.status = text } } }
            let fresh = justCompressed
            agent.shouldPause = { message in
                await self.needsSummary(turn.model, message.contextTokens) && canCompress
                    // A summary that did not free enough room will not do so the second time either
                    && !(fresh && (message.stepCount ?? 0) <= 1)
            }
            let (message, ending) = try await agent.run(history)
            show(message, in: replyNode, session)
            guard ending == .paused else {
                if ending != .awaitingApproval { finishedTurn(session, message, canCompress: canCompress) }
                return
            }
            finishMessages(session)
            session.status = "Compressing…"
            try await insertSummary(session, extra: "", keep: 0, midTurn: true)
            session.status = nil
            justCompressed = true
            target = nil
        }
    }

    private func show(_ message: Message, in nodeID: ID, _ session: Session) {
        // Updates can arrive after the reply was stopped
        guard session.isRunning, !Task.isCancelled else { return }
        session.replyID = message.id
        session.chat.upsert(message, in: nodeID)
        onProgress(session)
        // A long reply is saved now and then in case iOS ends the app
        if Date.now.timeIntervalSince(session.lastSave) > 10 { save(session) }
    }

    private func finishedTurn(_ session: Session, _ message: Message, canCompress: Bool) {
        if session.chat.title.isBlank, settings.autoTitle { Task { await makeTitle(session, reports: false) } }
        memory.finishedTurn(session.chat)
        guard canCompress, session.compressedReply != message.id,
              let model = settings.model(of: session.chat), needsSummary(model, message.contextTokens) else { return }
        session.compressedReply = message.id
        // After this turn has ended
        Task { compress(session) }
    }

    // MARK: Titles

    public func makeTitle(_ session: Session, reports: Bool = true) async {
        do {
            let title = try await Turn.title(settings, session.chat, store, device, transport)
            rename(session.id, title)
        } catch { report(error, "Failed to write a title", session.id) }
    }

    public func makeTitle(_ id: ID) async {
        if let session = await open(id) { await makeTitle(session) }
    }

    // MARK: Compression

    private func needsSummary(_ model: Model, _ tokens: Int?) -> Bool {
        guard settings.autoCompress, let tokens, model.contextLength > 0 else { return false }
        return Double(tokens) >= Double(model.contextLength) * settings.compressThreshold
    }

    public func compress(_ session: Session, extra: String = "", keep: Int = 0) {
        guard !session.isRunning else { return }
        session.isCompressing = true
        begin(session) { [weak self] in
            session.status = "Compressing…"
            try await self?.insertSummary(session, extra: extra, keep: keep, midTurn: false)
        }
    }

    private func insertSummary(_ session: Session, extra: String, keep: Int, midTurn: Bool) async throws {
        let nodes = session.chat.nodes
        let previous = nodes.lastIndex { $0.message.isCheckpoint } ?? -1
        let end = nodes.count - max(keep, 0)
        guard end > previous + 1 else {
            throw APIError(keep > 0 ? "There are not enough messages to compress" : "There is nothing to compress")
        }
        guard !nodes[(previous + 1)..<end].contains(where: { $0.message.tools.contains { $0.isPending || $0.canResume } }) else {
            throw APIError("Answer the waiting tool requests first")
        }
        let turn = try Turn(settings, session.chat, store, device, transport)
        let summary = try await turn.summarise(Array(session.chat.messages.prefix(end)), extra: extra, midTurn: midTurn)
        try Task.checkCancellation()
        guard session.chat.insertSummary(summary, after: nodes[end - 1].id) else { throw APIError("The chat changed while it was compressed") }
        save(session)
    }

    // MARK: Messages

    public func edit(_ messageID: ID, _ parts: [Part], in session: Session) {
        guard parts.contains(where: \.isUserContent) else { return }
        change(session) { $0.edit(messageID, cleaned(parts, $0)) }
    }

    public func delete(_ messageID: ID, in session: Session) {
        guard !session.isRunning else { return }
        change(session) { $0.delete(messageID) }
    }

    public func select(_ version: Int, of nodeID: ID, in session: Session) { change(session) { $0.select(version, in: nodeID) } }

    public func fork(_ messageID: ID, in session: Session) -> Session? {
        let titles = Set(chats.map(\.title))
        guard var chat = session.chat.fork(at: messageID, titles: titles, copyFile: store.files.duplicate) else { return nil }
        settings.bind(&chat)
        let fork = Session(chat)
        sessions[chat.id] = fork
        save(fork)
        // Its messages were read as part of the original
        try? store.setConsolidated(chat.id, .now)
        return fork
    }

    public func setPrompt(_ text: String?, in session: Session) { change(session) { $0.systemPrompt = text?.nonBlank } }

    // MARK: Choices below the message box

    public func setModel(_ id: ID, in session: Session) {
        if session.chat.config != nil {
            let search = settings.model(id)?.tools.contains(.search) == true
            change(session) {
                $0.config?.modelID = id
                $0.config?.search = search
            }
        } else {
            var assistant = settings.assistant(session.chat.assistantID)
            assistant.modelID = id
            settings.update(assistant)
        }
    }

    public func setReasoning(_ level: ReasoningLevel, in session: Session) {
        if session.chat.config != nil {
            change(session) { $0.config?.reasoning = level }
        } else {
            var assistant = settings.assistant(session.chat.assistantID)
            assistant.reasoning = level
            settings.update(assistant)
        }
    }

    public func setSearch(_ on: Bool, in session: Session) {
        if session.chat.config != nil {
            change(session) { $0.config?.search = on }
        } else if var model = settings.model(of: session.chat), var provider = settings.provider(of: model) {
            model.tools.removeAll { $0 == .search }
            if on { model.tools.append(.search) }
            provider.models = provider.models.map { $0.id == model.id ? model : $0 }
            settings.update(provider)
        }
    }

    // MARK: Chats in the list

    public func rename(_ id: ID, _ title: String) {
        sessions[id]?.chat.title = title
        sessions[id]?.saved?.title = title
        attempt("Failed to rename the chat") { try store.set(id, title: title) }
        reload()
    }

    public func pin(_ id: ID, _ pinned: Bool) {
        sessions[id]?.chat.isPinned = pinned
        sessions[id]?.saved?.isPinned = pinned
        attempt("Failed to pin the chat") { try store.set(id, pinned: pinned) }
        reload()
    }

    public func move(_ id: ID, toFolder folder: ID?) {
        sessions[id]?.chat.folderID = folder
        sessions[id]?.saved?.folderID = folder
        attempt("Failed to move the chat") { try store.set(id, folder: .some(folder)) }
        reload()
    }

    public func move(_ id: ID, toAssistant assistant: ID) {
        for path in [\Session.chat.assistantID] { sessions[id]?[keyPath: path] = assistant }
        sessions[id]?.chat.folderID = nil
        sessions[id]?.saved?.assistantID = assistant
        sessions[id]?.saved?.folderID = nil
        attempt("Failed to move the chat") { try store.set(id, assistant: assistant) }
        reload()
    }

    /// Takes chats out of the list. They are deleted by `emptyBin`, and `restoreRemoved` brings them back until then.
    public func remove(_ ids: [ID]) {
        for id in ids {
            guard let session = sessions[id] else { continue }
            if session.isSaved { save(session) }
            session.task?.cancel()
            session.saved = nil
            sessions[id] = nil
        }
        removed.formUnion(ids)
        reload()
    }

    public func restoreRemoved() {
        removed = []
        reload()
    }

    public func emptyBin() {
        guard !removed.isEmpty else { return }
        for id in removed { attempt("Failed to delete the chat") { try store.deleteChat(id) } }
        removed = []
        reload()
    }

    public func deleteChat(_ id: ID) {
        remove([id])
        emptyBin()
    }

    public func addFolder(_ name: String) {
        attempt("Failed to add the folder") { try store.addFolder(name, to: settings.assistantID) }
        reload()
    }

    public func rename(_ folder: Folder, _ name: String) {
        var folder = folder
        folder.name = name
        attempt("Failed to rename the folder") { try store.save(folder) }
        reload()
    }

    public func order(_ folders: [Folder]) {
        attempt("Failed to move the folder") {
            for (index, folder) in folders.enumerated() {
                var folder = folder
                folder.order = index
                try store.save(folder)
            }
        }
        reload()
    }

    public func deleteFolder(_ id: ID) {
        for session in sessions.values where session.chat.folderID == id {
            session.chat.folderID = nil
            session.saved?.folderID = nil
        }
        attempt("Failed to delete the folder") { try store.deleteFolder(id) }
        reload()
    }

    // MARK: Assistants

    public func deleteAssistant(_ id: ID) {
        guard settings.assistants.count > 1 else { return }
        for session in sessions.values where session.chat.assistantID == id {
            session.task?.cancel()
            sessions[session.id] = nil
        }
        attempt("Failed to delete the assistant") { try store.deleteAssistantData(id) }
        settings.assistants.removeAll { $0.id == id }
        settings = settings.normalized()
        reload()
    }

    /// A copy with the same settings, without the chats
    public func copyAssistant(_ id: ID, memories: Bool = true) {
        guard let index = settings.assistants.firstIndex(where: { $0.id == id }) else { return }
        let original = settings.assistants[index]
        var copy = original
        copy.id = newID()
        copy.name = original.title + " (Copy)"
        if memories { attempt("Failed to copy the memories") { try store.copyMemories(from: original.id, to: copy.id) } }
        settings.assistants.insert(copy, at: index + 1)
    }

    // MARK: Backups

    public func restore(_ archive: URL, _ contents: Store.BackupContents) async throws -> Store.Restored {
        // Their ids can be in the backup too
        emptyBin()
        for session in sessions.values { session.task?.cancel() }
        sessions = [:]
        saveTask?.cancel()
        let current = settings
        let result = try await Task.detached { [store] in try store.restore(archive, contents, keeping: current) }.value
        if let new = result.settings { settings = new }
        reload()
        return result
    }
}
