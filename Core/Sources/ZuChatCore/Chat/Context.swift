import Foundation
import Synchronization

/// How much of a chat a request may hold
public struct ContextWindow: Sendable, Hashable {
    /// What can be chosen, in tokens. 0 is as much as the model can take.
    public static let steps = [500, 1000, 2000, 5000, 10000, 20000, 50000, 100_000, 0]

    /// In tokens; 0 when the model does not say how much it can take
    public let limit: Int
    /// As much as the model can take. Only then does it make sense to summarise a chat before it is full.
    public let isMax: Bool

    public init(_ chosen: Int, _ model: Model?) {
        let most = model?.contextLength ?? 0
        isMax = chosen <= 0 || most > 0 && chosen >= most
        limit = isMax ? most : chosen
    }

    /// The sizes are partly guesses, and past the end of the model everything would fail
    var room: Int { isMax ? Int(Double(limit) * 0.97) : limit }
}

extension Settings {
    /// The one of the assistant if it has its own, or else the one for all chats
    public func contextWindow(of chat: Chat, _ model: Model?) -> ContextWindow { ContextWindow(assistant(chat.assistantID).contextWindow ?? contextWindow, model) }
}

/// What the next request of a chat takes
public struct ContextUse: Sendable, Hashable {
    public var tokens: Int
    public var window: ContextWindow
}

// MARK: Guessing

/// The app has no tokenizer. It goes by the length of the text, and by how far off that was in the last request that OpenRouter counted.
private enum Guess {
    static func of(_ text: String) -> Int { (text.utf8.count + 3) / 4 }
}

extension Part {
    fileprivate func guess(_ documents: (String) -> Int) -> Int {
        switch kind {
        case .text(let text), .notice(_, let text): Guess.of(text)
        case .reasoning(let reasoning): Guess.of(reasoning.text)
        case .tool(let tool): Guess.of(tool.input) + tool.output.reduce(8) { $0 + $1.guess(documents) }
        case .document(let url, _, _): documents(url)
        case .serverTool: 50
        // Counted very differently from model to model
        case .image, .audio, .video: 1000
        }
    }
}

extension Tool {
    var guess: Int { Guess.of(name) + Guess.of(description) + Guess.of(schema.text) + 8 }
}

extension Documents {
    private static let sizes = Mutex<[String: Int]>([:])

    /// nil until the document was read once
    static func size(_ url: String) -> Int? { sizes.withLock { $0[url] } }

    /// Reads the documents of messages that are not known yet
    static func measure(_ messages: [Message], files: Files, device: Device) {
        for part in messages.flatMap(\.parts) {
            guard case .document(let url, _, _) = part.kind, size(url) == nil else { continue }
            let text = expand(Message(role: .user, parts: [part]), files: files, device: device).text
            sizes.withLock { $0[url] = Guess.of(text) }
        }
    }
}

// MARK: Leaving out

/// The messages that a request holds
struct ContextShare {
    var messages: [Message]
    var tokens: Int
    /// The guess behind it, to compare with what OpenRouter counts
    var estimate: Int
}

extension [Message] {
    /// Starts at the last summary, and leaves out the oldest messages once the instructions, the tools and all messages come to more than the window.
    /// The newest message is always there, and a reply stays together with its question and its tools.
    /// Messages are left out in larger steps, not one by one, because providers only cache requests that begin the same way as the one before.
    func share(of window: ContextWindow, overhead: Int, documents: (String) -> Int = { Documents.size($0) ?? 0 }) -> ContextShare {
        guard !isEmpty else { return ContextShare(messages: [], tokens: overhead, estimate: overhead) }
        let first = lastIndex(where: \.isCheckpoint) ?? 0
        // Added up from the end: what the messages from each one on come to
        var sums = [Int](repeating: 0, count: count + 1)
        for index in stride(from: count - 1, through: first, by: -1) { sums[index] = sums[index + 1] + self[index].parts.reduce(4) { $0 + $1.guess(documents) } }
        let summary = self[first].isCheckpoint ? sums[first] - sums[first + 1] : 0
        func estimate(_ start: Int) -> Int { overhead + sums[start] + (start > first ? summary : 0) }

        var ratio = 1.0
        if let index = lastIndex(where: { $0.role == .assistant && ($0.lastUsage ?? $0.usage)?.prompt ?? 0 > 0 }), let counted = (self[index].lastUsage ?? self[index].usage)?.prompt {
            // Replies from before this was written down held everything since the last summary
            let guessed = self[index].request?.estimate ?? (index > first ? overhead + sums[first] - sums[index] : 0)
            if guessed > 0 { ratio = Swift.min(Swift.max(Double(counted) / Double(guessed), 0.25), 5) }
        }
        func tokens(_ start: Int) -> Int { Int(Double(estimate(start)) * ratio) }

        var start = first
        // Goes on where the last request started, as long as nobody changed the window
        if let last = self.last(where: { $0.request != nil })?.request, last.window == window.limit, let index = lastIndex(where: { $0.id == last.first }), index > first { start = index }
        if window.limit > 0, tokens(start) > window.room {
            let goal = Int(Double(window.room) * 0.7), starts = indices.filter { $0 > start && self[$0].role == .user }
            start = starts.first { tokens($0) <= goal } ?? starts.last ?? start
        }
        return ContextShare(messages: (start > first && self[first].isCheckpoint ? [self[first]] : []) + self[start...], tokens: tokens(start), estimate: estimate(start))
    }
}

extension Engine {
    /// How full the context is with what the next request would send, with the text that is being typed
    public func context(of session: Session) -> ContextUse {
        let chat = session.chat, model = model(of: chat), window = settings.contextWindow(of: chat, model)
        var messages = chat.messages
        if !session.draft.isBlank || !session.attachments.isEmpty { messages.append(Message(id: "draft", role: .user, parts: [.text(session.draft)] + session.attachments)) }
        guard !messages.isEmpty else { return ContextUse(tokens: 0, window: window) }
        measure(messages)
        return ContextUse(tokens: messages.share(of: window, overhead: overhead(of: session, model)).tokens, window: window)
    }

    /// Instructions, memories and tools. Kept, as the text field asks with every letter.
    private func overhead(of session: Session, _ model: Model?) -> Int {
        let assistant = settings.assistant(session.chat.assistantID), prompt = session.chat.systemPrompt
        if let known = session.overhead, known.assistant == assistant, known.modelID == model?.id, known.prompt == prompt { return known.tokens }
        let memories = assistant.memory ? (try? store.memories(assistant.memoryID)) ?? [] : []
        let tools = Turn.tools(assistant, session.chat, model, store, device)
        let tokens = Turn.overhead(Turn.instructions(assistant, session.chat, memories, tools), tools)
        session.overhead = (assistant, model?.id, prompt, tokens)
        return tokens
    }

    /// Documents are read in the background, and the number follows
    private func measure(_ messages: [Message]) {
        _ = measured
        let new = messages.filter { $0.parts.contains { if case .document(let url, _, _) = $0.kind { Documents.size(url) == nil } else { false } } }
        guard !new.isEmpty, !isMeasuring else { return }
        isMeasuring = true
        Task { [store, device] in
            _ = await background { Documents.measure(new, files: store.files, device: device) }
            isMeasuring = false
            measured += 1
        }
    }
}
