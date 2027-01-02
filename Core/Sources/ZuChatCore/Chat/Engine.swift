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
    public var attachments: [Part] = [] { didSet { onAttachments() } }
    /// A part of a reply that the next message is about
    public var quote: String?

    @ObservationIgnored var task: Task<Void, Never>?
    @ObservationIgnored var saved: Chat?
    @ObservationIgnored var lastSave = Date.distantPast
    @ObservationIgnored var compressedReply: ID?
    /// The size of the instructions and tools, and what it was worked out for
    @ObservationIgnored var overhead: (assistant: Assistant, modelID: ID?, prompt: String?, tokens: Int)?
    /// What the instructions of the last request held, for as long as a provider keeps that
    @ObservationIgnored var cached: CachedMemories?

    init(_ chat: Chat, saved: Chat? = nil) {
        id = chat.id
        self.chat = chat
        self.saved = saved
    }

    public var isSaved: Bool { saved != nil }
    /// Gone when another chat is opened, unless it is kept with `Engine.keep`
    public var isTemporary: Bool { chat.isTemporary }
    /// Every file that was ever in a temporary chat, as they all go with it
    @ObservationIgnored var files: Set<String> = []
    /// Something was sent in a temporary chat
    @ObservationIgnored var isUsed = false
    @ObservationIgnored var onAttachments: () -> Void = {}
}

struct CachedMemories {
    var files: [MemoryFile]
    var bank: ID
    var modelID: ID?
    /// `Store.ownChanges` at that time
    var changes: Int
    var at: Date
}

public struct Failure: Identifiable, Sendable, Hashable {
    public let id = newID()
    public var title: String
    public var message: String
    public var chatID: ID?
    /// Nobody runs the chosen model at the moment, which another model solves
    public var isOffline = false
    /// There is no reply because of it. Shown in the chat, where the reply would be.
    public var isReply = false
    /// Where the reply was meant to go, if there is something already, and what had arrived of it
    public var nodeID: ID?
    var replyID: ID?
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
    /// Everything OpenRouter offers
    public private(set) var models = ModelList.empty
    public private(set) var isCheckingModels = false
    /// Whether models can be used at the moment
    public let uptime: Uptime

    public let store: Store
    public let memory: MemoryKeeper
    @ObservationIgnored public let device: Device
    @ObservationIgnored public let transport: any Transport
    /// Called when replies start and end, to keep the app awake and to notify
    @ObservationIgnored public var onStart: (Session) -> Void = { _ in }
    @ObservationIgnored public var onProgress: (Session) -> Void = { _ in }
    @ObservationIgnored public var onEnd: (Session, _ failed: Bool) -> Void = { _, _ in }
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Counts up when the size of a document becomes known
    var measured = 0
    @ObservationIgnored var isMeasuring = false
    @ObservationIgnored private var tracked: Set<String> = []
    /// Assistants the user deleted whose chats, files and memories are still going, in the order in which they go
    private var leaving: [Departure] = []
    @ObservationIgnored private var deleting: Task<Void, Never>?
    @ObservationIgnored private var isRestoring = false
    /// Chats went with their assistant
    @ObservationIgnored public var onDeleted: ([ID]) -> Void = { _ in }
    /// An assistant could not be deleted and is back
    @ObservationIgnored public var onDeleteFailed: (Assistant, any Error) -> Void = { _, _ in }
    /// For the tests: waits before each chat
    @ObservationIgnored public var beforeDeleting: @Sendable () async throws -> Void = {}

    public init(store: Store, device: Device = Device(), transport: any Transport = URLSessionTransport()) throws {
        self.store = store
        self.device = device
        self.transport = transport
        var settings = try store.loadSettings()
        // A list that cannot be read must not keep the app from starting
        let departures = (try? store.departures()) ?? []
        if !departures.isEmpty {
            settings.assistants.removeAll { assistant in departures.contains { $0.id == assistant.id } }
            settings = settings.normalized()
            for departure in departures { store.refuse(departure.id) }
        }
        self.settings = settings
        uptime = Uptime(transport)
        let box = Box()
        memory = MemoryKeeper(Consolidator(store: store, device: device, transport: transport)) { box.engine?.settings ?? settings } models: { box.engine?.models ?? .empty }
        box.engine = self
        attempt("Failed to delete the files of a temporary chat") { try store.deleteLeftovers() }
        reload()
        // Takes a moment, which the start of the app does not wait for. Until then models go by their ids.
        loading = Task { [weak self, file = store.modelsURL] in
            let list = await background { try ModelList(Data(contentsOf: file), checked: file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast) }
            // Prices used to have a file of their own
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent().appending(path: "prices.json"))
            if let self, let list, self.models.isEmpty { self.models = list }
        }
        leaving = departures
        goOnDeleting()
    }

    @MainActor private final class Box { weak var engine: Engine? }

    // MARK: Models

    public func model(_ id: ID?) -> Model? { settings.model(id, in: models) }
    public func model(of chat: Chat) -> Model? { settings.model(of: chat, in: models) }

    /// Reads the list of OpenRouter, with what models can do and cost, when the last one is a day old or when asked to. It is free and needs no key.
    /// A failed or empty answer never replaces what is there.
    public func checkModels(now: Bool = false) async throws {
        await loading?.value
        guard !isCheckingModels, now || -models.checked.timeIntervalSinceNow > 86400 else { return }
        isCheckingModels = true
        defer { isCheckingModels = false }
        var request = HTTPRequest(OpenRouter.api + "/models")
        request.timeout = 60
        let (data, response) = try await transport.send(request)
        guard response.isSuccess else { throw APIError(response: response, body: data) }
        guard let list = await background({ try ModelList(data, checked: .now) }), !list.isEmpty else { throw APIError("OpenRouter sent no models") }
        models = list
        try data.write(to: store.modelsURL, options: .atomic)
    }

    /// Shown as an alert in its chat
    public func reportOffline(_ model: Model, _ chatID: ID) {
        failures.append(offline(model, chatID))
    }

    private func offline(_ model: Model, _ chatID: ID) -> Failure {
        Failure(title: "\(model.title) Is Offline", message: "None of the companies that run it answers at the moment. Choose another model or try again later.", chatID: chatID, isOffline: true)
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

    public func newChat(folder: ID? = nil, temporary: Bool = false) -> Session {
        let assistant = settings.assistant
        var chat = Chat(assistantID: assistant.id, folderID: folder)
        chat.nodes = assistant.presets.map { preset in
            var message = preset
            message.id = newID()
            message.createdAt = .now
            return Node(message)
        }
        chat.isTemporary = temporary
        let session = Session(chat)
        sessions[chat.id] = session
        if temporary { session.onAttachments = { [weak self] in self?.track() } }
        return session
    }

    public func open(_ id: ID) async -> Session? {
        if let session = sessions[id] { return session }
        guard let chat = await background({ [store] in try store.chat(id) }) ?? nil else { return nil }
        if let session = sessions[id] { return session }
        guard !leavingIDs.contains(chat.assistantID) else { return nil }
        let session = Session(chat, saved: chat)
        sessions[id] = session
        return session
    }

    /// Lets go of chats that are not on screen and have nothing running, and of temporary ones for good
    public func close(except id: ID?) {
        for session in sessions.values where session.id != id {
            if session.isTemporary { discard(session) } else if !session.isRunning, session.draft.isEmpty, session.attachments.isEmpty, session.quote == nil { sessions[session.id] = nil }
        }
    }

    // MARK: Temporary chats

    private func discard(_ session: Session) {
        track()
        session.task?.cancel()
        sessions[session.id] = nil
        failures.removeAll { $0.chatID == session.id }
        deleteFiles(of: session)
    }

    private func deleteFiles(of session: Session) {
        session.files.formUnion(session.chat.files)
        attempt("Failed to delete the files of the chat") { try store.deleteUnused(session.files) }
        track()
    }

    /// Writes down which files belong to temporary chats
    private func track() {
        var files = Set<String>()
        for session in sessions.values where session.isTemporary {
            session.files.formUnion(session.chat.files)
            session.files.formUnion(session.attachments.flatMap(\.files))
            files.formUnion(session.files)
        }
        guard files != tracked else { return }
        tracked = files
        try? store.track(files)
    }

    /// Makes a temporary chat an ordinary one, with all of its messages
    public func keep(_ session: Session) {
        guard session.isTemporary else { return }
        session.chat.isTemporary = false
        session.overhead = nil
        let unused = session.files.subtracting(session.chat.files).subtracting(session.attachments.flatMap(\.files))
        session.files = []
        if session.isUsed { save(session, touch: true) }
        attempt("Failed to delete old files of the chat", session.id) { try store.deleteUnused(unused) }
        track()
        // While a reply is being written, its end does this
        if session.isUsed, !session.isRunning, session.chat.messages.last?.role == .assistant, !session.chat.isAwaitingApproval { settle(session) }
    }

    // MARK: Saving

    private func save(_ session: Session, touch: Bool = false) {
        if touch { session.chat.updatedAt = .now }
        settings.bind(&session.chat, in: models)
        if session.isTemporary {
            session.isUsed = true
            return track()
        }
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
        if session.isSaved || session.isUsed { save(session, touch: touch) }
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

    /// Goes on with a reply that was cut off
    public func goOn(_ session: Session) {
        guard !session.isRunning, session.chat.messages.last?.isCutOff == true else { return }
        start(session)
    }

    /// Asks again for a reply that failed
    public func retry(_ failure: Failure, in session: Session) {
        guard !session.isRunning, failure.isReply else { return }
        guard let node = session.chat.nodes.first(where: { $0.id == failure.nodeID }), node.message.role == .assistant else { return start(session) }
        // Finished steps and answers to questions are not asked for twice, nor is the first part of a reply that was cut off
        let message = node.message, goesOn = message.id == failure.replyID && (message.isCutOff || !message.tools.isEmpty) && node.id == session.chat.nodes.last?.id
        start(session, regenerating: goesOn ? nil : node.id)
    }

    /// The failed reply of a chat
    public func failedReply(in id: ID) -> Failure? { failures.last { $0.isReply && $0.chatID == id } }

    private func forgetFailedReply(in id: ID) {
        if failures.contains(where: { $0.isReply && $0.chatID == id }) { failures.removeAll { $0.isReply && $0.chatID == id } }
    }

    public func decide(_ approval: Approval, tool id: ID, in session: Session) {
        guard !session.isRunning, session.chat.setApproval(approval, tool: id) else { return }
        func message() -> Message? { session.chat.messages.first { $0.tools.contains { $0.id == id } } }
        if let tool = message()?.tools.first(where: { $0.id == id }), tool.name == Proposal.toolName { session.chat.finish(id, with: Proposal.answer(settle(tool, for: session.chat.assistantID))) }
        save(session)
        // After a change to a list there is nothing more to say
        if !session.chat.isAwaitingApproval, message()?.endsWithProposals != true { start(session) }
    }

    /// Changes the list of the user, if they approved
    private func settle(_ tool: ToolCall, for id: ID) -> Proposal.Outcome {
        guard tool.approval == .approved else { return .dismissed }
        var assistant = settings.assistant(id)
        guard !assistant.writesOwn, let proposal = Proposal(tool.arguments), assistant.setup.apply(proposal) else { return .failed }
        settings.update(assistant)
        return .made
    }

    public func stop(_ session: Session) { session.task?.cancel() }

    private func start(_ session: Session, regenerating nodeID: ID? = nil) {
        forgetFailedReply(in: session.id)
        begin(session, regenerating: nodeID) { [weak self] in try await self?.runTurn(session, regenerating: nodeID) }
    }

    private func begin(_ session: Session, regenerating nodeID: ID? = nil, _ work: @escaping @MainActor () async throws -> Void) {
        session.startedAt = .now
        session.replyID = nil
        session.overhead = nil
        onStart(session)
        session.task = Task {
            var failed = false
            do {
                try await work()
            } catch {
                let cancelled = error is CancellationError || Task.isCancelled
                failed = !cancelled
                if !cancelled { await explain(error, session, nodeID) }
            }
            if Task.isCancelled { session.chat.cancelUnfinishedTools() }
            finishMessages(session, failed: failed)
            session.status = nil
            session.startedAt = nil
            session.replyID = nil
            session.isCompressing = false
            session.task = nil
            // Memories may have changed
            session.overhead = nil
            if session.isSaved || session.isTemporary { save(session, touch: true) }
            // Closed in the meantime
            if session.isTemporary, sessions[session.id] == nil { deleteFiles(of: session) }
            onEnd(session, failed)
        }
    }

    private func explain(_ error: any Error, _ session: Session, _ nodeID: ID?) async {
        var failure = Failure(title: session.isCompressing ? "Failed to compress the chat" : "Failed to get a reply", message: error.localizedDescription, chatID: session.id)
        // A refused key, missing credit or no connection has nothing to do with the model
        if ![401, 402].contains((error as? APIError)?.status), !(error is URLError), let model = model(of: session.chat), await uptime.ask(model) { failure = offline(model, session.id) }
        if !session.isCompressing {
            failure.isReply = true
            failure.replyID = session.replyID
            failure.nodeID = nodeID ?? session.replyID.flatMap(session.chat.nodeIndex).map { session.chat.nodes[$0].id }
        }
        failures.append(failure)
    }

    /// Closes thinking left open by an interrupted reply, and drops replies with nothing in them
    private func finishMessages(_ session: Session, failed: Bool = false) {
        guard let id = session.replyID, let index = session.chat.nodeIndex(of: id),
              var message = session.chat.nodes[index].messages.first(where: { $0.id == id }) else { return }
        // Calls that had not fully arrived, which would take the whole reply with them
        if failed { message.parts.removeAll { $0.tool.map { !$0.isExecuted && $0.approval == .auto } == true } }
        if message.isEmpty {
            session.chat.delete(id)
        } else {
            message.finishReasoning()
            message.finishedAt = message.finishedAt ?? .now
            session.chat.upsert(message, in: session.chat.nodes[index].id)
        }
    }

    private func runTurn(_ session: Session, regenerating nodeID: ID?) async throws {
        await loading?.value
        settings.bind(&session.chat, in: models)
        let end = nodeID.flatMap { id in session.chat.nodes.firstIndex { $0.id == id } }
        session.chat.dropBrokenToolCalls(before: end)
        let turn = try turn(for: session)
        defer { session.cached?.at = .now }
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
                prepare: { turn.replyRequest($0) },
                polish: { turn.polish($0, finished: $1, startedAt: started) },
                record: { turn.record($0, for: .chat) },
                update: { [replyNode] message in await self.show(message, in: replyNode, session) }
            )
            agent.status = { text in await MainActor.run { if session.status != text { session.status = text } } }
            let fresh = justCompressed
            agent.shouldPause = { message in
                await self.needsSummary(turn.window, message.contextTokens) && canCompress
                    // A summary that did not free enough room will not do so the second time either
                    && !(fresh && (message.stepCount ?? 0) <= 1)
            }
            let (message, ending) = try await agent.run(history)
            show(message, in: replyNode, session)
            guard ending == .paused else {
                if ending != .awaitingApproval || message.endsWithProposals { finishedTurn(session, message, canCompress: canCompress && !message.tools.contains(where: \.isPending)) }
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

    /// Memories are in the instructions, and a new one would end the cache of the whole chat. So as long as there is one, the chat goes on with those it began with:
    /// what was written since is in the chat itself, or comes from others and can wait. What the user changed counts at once.
    private func turn(for session: Session) throws -> Turn {
        let assistant = settings.assistant(of: session.chat), bank = assistant.memoryID, changes = store.ownChanges.withLock { $0[bank] ?? 0 }
        let model = settings.model(of: session.chat, in: models), life = model?.life(settings.caching(of: assistant)).seconds ?? 0
        guard assistant.memory, life > 0 else {
            session.cached = nil
            return try Turn(settings, models, session.chat, store, device, transport)
        }
        if let cached = session.cached, cached.bank == bank, cached.modelID == model?.id, cached.changes == changes, -cached.at.timeIntervalSinceNow < life {} else {
            session.cached = CachedMemories(files: try store.memories(bank), bank: bank, modelID: model?.id, changes: changes, at: .now)
        }
        return try Turn(settings, models, session.chat, store, device, transport, memories: session.cached?.files)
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
        if !session.isTemporary { settle(session) }
        guard canCompress, session.compressedReply != message.id,
              needsSummary(settings.contextWindow(of: session.chat, model(of: session.chat)), message.contextTokens) else { return }
        session.compressedReply = message.id
        // After this turn has ended
        Task { compress(session) }
    }

    /// A title for a chat that has none, and what is worth remembering
    private func settle(_ session: Session) {
        if session.chat.title.isBlank, settings.autoTitle { Task { await makeTitle(session, reports: false) } }
        memory.finishedTurn(session.chat)
    }

    // MARK: Titles

    public func makeTitle(_ session: Session, reports: Bool = true) async {
        do {
            let title = try await Turn.title(settings, models, session.chat, store, device, transport)
            rename(session.id, title)
        } catch { if reports { report(error, "Failed to write a title", session.id) } }
    }

    public func makeTitle(_ id: ID) async {
        if let session = await open(id) { await makeTitle(session) }
    }

    // MARK: Compression

    /// With a small window, old messages are left out instead: every message would make a new summary
    private func needsSummary(_ window: ContextWindow, _ tokens: Int?) -> Bool {
        guard settings.autoCompress, let tokens, window.isMax, window.limit > 0 else { return false }
        return Double(tokens) >= Double(window.limit) * settings.compressThreshold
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
        let turn = try turn(for: session)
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
        forgetFailedReply(in: session.id)
        change(session) { $0.delete(messageID) }
    }

    public func select(_ version: Int, of nodeID: ID, in session: Session) { change(session) { $0.select(version, in: nodeID) } }

    public func fork(_ messageID: ID, in session: Session) -> Session? {
        let titles = Set(chats.map(\.title))
        guard !session.isTemporary, var chat = session.chat.fork(at: messageID, titles: titles, copyFile: store.files.duplicate) else { return nil }
        settings.bind(&chat, in: models)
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
            change(session) { $0.config?.modelID = id }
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

    /// Deletes chats of private assistants whose time is up, counted from the last message. The one on screen and replies being written are left alone.
    @discardableResult public func deleteExpired(except open: ID? = nil, at now: Date = .now) -> [ID] {
        var deleted: [ID] = []
        for assistant in settings.assistants where assistant.isPrivate {
            guard let life = assistant.chatLife else { continue }
            attempt("Failed to delete old chats") {
                for chat in try store.chats(of: assistant.id) where chat.id != open && now.timeIntervalSince(chat.updatedAt) >= life.seconds {
                    if sessions[chat.id]?.isRunning == true { continue }
                    sessions[chat.id]?.saved = nil
                    sessions[chat.id] = nil
                    removed.remove(chat.id)
                    try store.deleteChat(chat.id)
                    deleted.append(chat.id)
                }
            }
        }
        if !deleted.isEmpty { reload() }
        return deleted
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

    /// Those that are gone for the user while the work goes on
    public var leavingIDs: Set<ID> { Set(leaving.map(\.id)) }

    /// Whose chats a search across all assistants looks at. nil is all of them.
    public var searchedAssistants: [ID]? { settings.searchedAssistants ?? (leaving.isEmpty ? nil : settings.assistants.map(\.id)) }

    /// It is gone at once. Its chats, files and memories follow in the background, after those of any deleted before.
    public func deleteAssistant(_ id: ID) {
        guard settings.assistants.count > 1, let index = settings.assistants.firstIndex(where: { $0.id == id }) else { return }
        let assistant = settings.assistants[index], all = leaving + [Departure(assistant: assistant.raw, index: index)]
        // Written down first: from here on it goes, whatever happens to the app
        do { try store.write(all) } catch { return onDeleteFailed(assistant, error) }
        leaving = all
        store.refuse(id)
        for session in sessions.values where session.chat.assistantID == id {
            if session.isTemporary { discard(session) }
            session.task?.cancel()
            sessions[session.id] = nil
            failures.removeAll { $0.chatID == session.id }
        }
        settings.assistants.remove(at: index)
        settings = settings.normalized()
        // Not on one that asks for Face ID next
        if settings.isPrivate(settings.assistantID) { settings.assistantID = settings.startAssistant.id }
        saveSettings()
        reload()
        goOnDeleting()
    }

    /// Returns when nothing is being deleted any more
    public func finishDeleting() async { while let deleting { await deleting.value } }

    /// What is under way ends at its next step, and is taken up again by `goOnDeleting`
    func interruptDeleting() async {
        deleting?.cancel()
        await deleting?.value
    }

    private func goOnDeleting() {
        guard deleting == nil, !isRestoring, !leaving.isEmpty else { return }
        deleting = Task {
            while !Task.isCancelled, let next = leaving.first { await finish(next) }
            deleting = nil
        }
    }

    private func finish(_ departure: Departure) async {
        let id = departure.id
        do {
            let work = Task.detached(priority: .userInitiated) { [store, waits = beforeDeleting] in
                try await store.deleteData(of: id, files: departure.files, waits: waits) { await self.note($0, of: id) }
            }
            let chats = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            forget(departure)
            onDeleted(chats)
        } catch is CancellationError {
            return
        } catch {
            let assistant = Assistant(raw: departure.assistant)
            store.accept(id)
            if !settings.assistants.contains(where: { $0.id == id }) { settings.assistants.insert(assistant, at: min(departure.index, settings.assistants.count)) }
            forget(departure)
            onDeleteFailed(assistant, error)
        }
    }

    private func note(_ files: Set<String>, of id: ID) {
        guard let index = leaving.firstIndex(where: { $0.id == id }) else { return }
        leaving[index].files = files
        try? store.write(leaving)
    }

    /// The settings are written before the note is gone. The other way round, an app that ends in between would show the assistant again without its chats.
    private func forget(_ departure: Departure) {
        saveSettings()
        leaving.removeAll { $0.id == departure.id }
        try? store.write(leaving)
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
        close(except: nil)
        for session in sessions.values { session.task?.cancel() }
        sessions = [:]
        saveTask?.cancel()
        // What is being deleted may be in the backup
        isRestoring = true
        await interruptDeleting()
        defer {
            isRestoring = false
            goOnDeleting()
        }
        let current = settings
        let result = try await Task.detached { [store] in try store.restore(archive, contents, keeping: current) }.value
        if let new = result.settings {
            settings = new
            leaving.removeAll { departure in new.assistants.contains { $0.id == departure.id } }
        }
        store.refuse(only: leavingIDs)
        reload()
        return result
    }
}
