import Foundation
import Observation

enum MemoryPrompts {
    /// Profile and preferences in full, the other files as a list
    static func chat(_ files: [MemoryFile]) -> String {
        "<memory_system>\n\(Prompts.memoryIntro)\n\n\(state(files))\n\(Prompts.memoryRules)\n</memory_system>\n\n\(Prompts.memoryFormat)\n"
    }

    static func consolidation(fullReview: Bool) -> String {
        [Prompts.consolidationIntro, Prompts.memoryFormat, Prompts.consolidationWorkflow, fullReview ? Prompts.fullReview : nil]
            .compactMap { $0 }.joined(separator: "\n\n")
    }

    static func input(_ files: [MemoryFile], _ batches: [ChatBatch]) -> String {
        var text = state(files)
        if batches.isEmpty { text += "\n(no new conversation turns)" }
        for batch in batches {
            // Titles come from the model or the user and must not break the tag
            let title = String(batch.chat.title.map { "\"<>\n".contains($0) ? " " : $0 }).trimmed.nonBlank ?? "Untitled"
            text += """

                <conversation id="\(batch.chat.id)" title="\(title)">
                <recent_context>
                \(batch.context.nonBlank ?? "(none)")
                </recent_context>
                <new_turns>
                \(batch.turns)
                </new_turns>
                </conversation>

                """
        }
        return text.trimmed
    }

    private static func state(_ files: [MemoryFile]) -> String {
        func pinned(_ tag: String, _ path: String) -> String {
            let file = files.first { $0.path == path }
            return "<\(tag) version=\"\(file?.version ?? Store.newVersion)\">\n\(file?.content.trimmed.nonBlank ?? "(empty)")\n</\(tag)>\n"
        }
        let listed = files.filter { ![MemoryFile.profile, MemoryFile.preferences].contains($0.path) }.map { file in
            var line = "\(file.path) | \(file.description.nonBlank ?? "(no description)")"
            if !file.aliases.isEmpty { line += " | aliases: " + file.aliases.joined(separator: ", ") }
            return line + " | updated: " + DateText.local(file.updatedAt).prefix(10)
        }
        return pinned("profile", MemoryFile.profile) + "\n" + pinned("preferences", MemoryFile.preferences)
            + "\n<memory_listing>\n" + (listed.isEmpty ? "(no files yet)" : listed.joined(separator: "\n")) + "\n</memory_listing>\n"
    }
}

/// New turns of one chat, ready to be read for memories
struct ChatBatch: Sendable {
    static let maxTurns = 12

    private typealias Placed = (position: Int, message: Message)
    var chat: Chat
    var context = ""
    var turns = ""
    /// All new turns, including those left for the next run
    var count = 0
    /// Reading has reached this point once the batch is done
    var through: Date?

    private static func split(_ chat: Chat) -> (all: [Placed], turns: [[Placed]]) {
        let all = chat.dialogue.enumerated().filter { !$0.element.isCheckpoint }.map { Placed($0.offset, $0.element) }
        var turns: [[Placed]] = []
        for item in all {
            if item.message.role == .user { turns.append([item]) } else if !turns.isEmpty { turns[turns.count - 1].append(item) }
        }
        return (all, turns)
    }

    /// Chats from before memory was on are read from their last turns only
    static func start(_ chat: Chat) -> Date {
        let first = split(chat).turns.filter { !$0[0].message.text.isBlank }.suffix(maxTurns).first
        return first.map { $0[0].message.createdAt.addingTimeInterval(-0.001) } ?? Date(millis: 0)
    }

    init(_ chat: Chat, after done: Date) {
        self.chat = chat
        let (all, everything) = Self.split(chat)
        var new = everything.filter { $0[0].message.createdAt.millis > done.millis }
        var through = max(chat.updatedAt, everything.last?.last?.message.createdAt ?? .distantPast)
        if let last = everything.last {
            let reply = last[last.count - 1].message
            // A turn still being answered waits for its reply
            if reply.role != .assistant || reply.tools.contains(where: { !$0.isExecuted }) {
                new.removeAll { $0[0].position == last[0].position }
                through = last[0].message.createdAt.addingTimeInterval(-0.001)
            }
        }
        new.removeAll { $0[0].message.text.isBlank }
        count = new.count
        let batch = new.prefix(Self.maxTurns)
        if let last = batch.last?[0].message.createdAt {
            if let next = new.dropFirst(batch.count).first(where: { $0[0].message.createdAt > last }) {
                through = next[0].message.createdAt.addingTimeInterval(-0.001)
            }
            through = max(through, last)
        }
        self.through = through.millis > done.millis ? through : nil
        guard let first = batch.first?[0].position else { return }
        context = Self.transcript(all.filter { $0.position < first }.suffix(6), 500, 500)
        turns = Self.transcript(batch.flatMap { $0 }, 8000, 2000)
    }

    private static func transcript(_ items: some Sequence<Placed>, _ user: Int, _ assistant: Int) -> String {
        items.flatMap { position, message -> [String] in
            let limit = message.role == .user ? user : assistant
            let text = message.text.trimmed
            let line = text.isEmpty ? [] : ["[\(message.role.rawValue.uppercased()) #\(position)]: \(text.prefix(limit))\(text.count > limit ? "..." : "")"]
            return line + message.tools.compactMap { tool in
                tool.changedMemory.map { "[assistant updated memory: \(tool.name) \($0)]" }
            }
        }.joined(separator: "\n\n")
    }
}

public struct ConsolidationResult: Sendable, Hashable {
    public var finishedAt = Date.now
    public var changed: [String] = []
    public var deleted: [String] = []
    public var error: String?
    var readChats = 0
}

/// Reads new turns in the background and updates the memory files
struct Consolidator: Sendable {
    var store: Store
    var device: Device
    var transport: any Transport

    private static let window: TimeInterval = 7 * 24 * 3600

    func pending(_ chat: Chat) throws -> ChatBatch {
        let done: Date
        if let saved = try store.consolidated(chat.id) {
            done = saved
        } else {
            done = ChatBatch.start(chat)
            try store.setConsolidated(chat.id, done)
        }
        let batch = ChatBatch(chat, after: done)
        if batch.count == 0, let through = batch.through { try store.setConsolidated(chat.id, through) }
        return batch
    }

    func pending(bank: ID, _ settings: Settings, manual: Bool) throws -> [ChatBatch] {
        let assistants = settings.assistants.filter { $0.memory && $0.memoryID == bank && (manual || $0.autoMemory) }.map(\.id)
        guard !assistants.isEmpty else { return [] }
        var batches: [ChatBatch] = []
        for id in try store.unconsolidated(assistants, since: .now.addingTimeInterval(-Self.window), limit: 50) where batches.count < 8 {
            guard let chat = try store.chat(id) else { continue }
            let batch = try pending(chat)
            if batch.count > 0 { batches.append(batch) }
        }
        return batches
    }

    func run(bank: ID, _ settings: Settings, _ models: ModelList, manual: Bool, fullReview: Bool) async throws -> ConsolidationResult? {
        let assistants = settings.assistants.filter { $0.memory && $0.memoryID == bank }
        guard let assistant = assistants.first else { return nil }
        var batches: [ChatBatch] = []
        var length = 0
        for batch in try pending(bank: bank, settings, manual: manual) {
            length += batch.turns.count
            if batches.isEmpty || length <= 60_000 { batches.append(batch) }
        }
        let files = try store.memories(bank)
        guard !batches.isEmpty || (fullReview && !files.isEmpty) else { return nil }

        func usable(_ id: ID?) -> Model? { settings.model(id, in: models).flatMap { $0.can(.tool) ? $0 : nil } }
        // Without its own, it uses the model for titles, and with Apple's for those the one of the chats
        var reasoning = settings.titlesOnDevice ? .auto : settings.fastReasoning
        var chosen = usable(settings.memoryModelID)
        if chosen != nil { reasoning = settings.memoryReasoning }
        chosen = chosen ?? (settings.titlesOnDevice ? usable(settings.chatModelID) : usable(settings.fastModelID)) ?? batches.first.flatMap { settings.model(of: $0.chat, in: models) }
            ?? settings.model(assistant.modelID, in: models) ?? settings.model(settings.chatModelID, in: models)
        guard let model = chosen else { throw APIError("No model is available for memory") }

        let ids = assistants.map(\.id)
        let tools = MemoryTools.build(store, bank: bank, canDelete: fullReview) + [MemoryTools.search(store, ids), MemoryTools.read(store, ids)]
        let agent = Agent(
            client: try Turn.client(settings, store, device, transport),
            parameters: Parameters(model: model, reasoning: reasoning, tools: tools, streams: false),
            maxSteps: 32,
            prepare: { [prompt = MemoryPrompts.consolidation(fullReview: fullReview)] in ([.system(prompt)] + $0, nil) },
            record: { [store] in try? store.record($0, for: .memory, provider: OpenRouter.id, modelID: model.id, modelName: model.slug) },
            update: { _ in }
        )
        let (message, _) = try await agent.run([.user(MemoryPrompts.input(files, batches))])
        var result = ConsolidationResult()
        for batch in batches {
            guard let through = batch.through else { continue }
            try store.setConsolidated(batch.chat.id, through)
            result.readChats += 1
        }
        let left = Set(try store.memories(bank).map(\.path))
        let touched = Set(message.tools.compactMap(\.changedMemory))
        result.changed = touched.filter(left.contains).sorted()
        result.deleted = touched.subtracting(left).sorted()
        return result
    }
}

/// Decides when memories are updated: two minutes after the last reply, after six turns, or when asked
@MainActor @Observable public final class MemoryKeeper {
    public struct Status: Sendable, Hashable {
        public var pendingTurns = 0
        public var isRunning = false
        public var last: ConsolidationResult?
        public init() {}
    }

    public private(set) var status: [ID: Status] = [:]
    @ObservationIgnored private var timers: [ID: Task<Void, Never>] = [:]
    /// Banks whose last run failed wait for the next reply before trying again
    @ObservationIgnored private var failed: Set<ID> = []
    @ObservationIgnored private let worker: Consolidator
    @ObservationIgnored private let settings: @MainActor () -> Settings
    @ObservationIgnored private let models: @MainActor () -> ModelList
    @ObservationIgnored var idle: Duration = .seconds(120)

    init(_ worker: Consolidator, settings: @escaping @MainActor () -> Settings, models: @escaping @MainActor () -> ModelList) {
        self.worker = worker
        self.models = models
        self.settings = settings
    }

    func finishedTurn(_ chat: Chat) {
        let assistant = settings().assistant(chat.assistantID)
        guard assistant.memory, let turns = try? worker.pending(chat).count, turns > 0 else { return }
        let bank = assistant.memoryID
        failed.remove(bank)
        status[bank, default: Status()].pendingTurns = max(status[bank]?.pendingTurns ?? 0, turns)
        guard assistant.autoMemory else { return }
        schedule(bank, after: turns >= 6 ? .zero : idle)
    }

    /// Chats left over from the last time the app was open
    public func resume() async {
        let settings = settings()
        for bank in Set(settings.assistants.filter { $0.memory && $0.autoMemory }.map(\.memoryID)) {
            let turns = await count(bank)
            if turns > 0 { schedule(bank, after: idle) }
        }
    }

    public func refresh(_ bank: ID) async { _ = await count(bank) }

    private func count(_ bank: ID) async -> Int {
        let settings = settings()
        let turns = await background { [worker] in try worker.pending(bank: bank, settings, manual: true).reduce(0) { $0 + $1.count } } ?? 0
        status[bank, default: Status()].pendingTurns = turns
        return turns
    }

    private func schedule(_ bank: ID, after delay: Duration) {
        timers[bank]?.cancel()
        timers[bank] = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.run(bank, manual: false)
        }
    }

    /// Reads everything waiting and also tidies the existing files
    public func organise(_ bank: ID) {
        timers[bank]?.cancel()
        Task { await run(bank, manual: true) }
    }

    func run(_ bank: ID, manual: Bool) async {
        guard status[bank]?.isRunning != true, manual || !failed.contains(bank) else { return }
        status[bank, default: Status()].isRunning = true
        var total: ConsolidationResult?
        var fullReview = manual
        while true {
            do {
                guard let result = try await worker.run(bank: bank, settings(), models(), manual: manual, fullReview: fullReview) else { break }
                total = ConsolidationResult(
                    changed: Array(Set((total?.changed ?? []) + result.changed).subtracting(result.deleted)).sorted(),
                    deleted: Array(Set((total?.deleted ?? []) + result.deleted).subtracting(result.changed)).sorted()
                )
                failed.remove(bank)
                fullReview = false
                if !manual || result.readChats == 0 { break }
            } catch {
                failed.insert(bank)
                total = ConsolidationResult(error: error.localizedDescription)
                break
            }
        }
        status[bank]?.isRunning = false
        if let total { status[bank]?.last = total }
        _ = await count(bank)
    }
}

/// Runs work away from the main thread; nil when it fails
func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async -> T? {
    await Task.detached(priority: .userInitiated) { try? work() }.value
}
