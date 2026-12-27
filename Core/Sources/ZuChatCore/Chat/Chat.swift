import Foundation

/// One place in a chat, holding every version of the message there
public struct Node: Sendable, Hashable, Identifiable {
    public var id: ID
    public var messages: [Message]
    public var selected: Int

    public init(id: ID = newID(), messages: [Message], selected: Int = 0) {
        self.id = id
        self.messages = messages
        self.selected = min(max(selected, 0), max(messages.count - 1, 0))
    }

    public init(_ message: Message) { self.init(messages: [message]) }

    /// Nodes always hold at least one message
    public var message: Message { messages[selected] }
}

/// The model and thinking level of a chat, fixed on it once it has started
public struct ChatConfig: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init() { raw = [:] }
    public var modelID: ID? {
        get { raw["chatModelId", as: String.self] } set { raw["chatModelId", as: String.self] = newValue }
    }
    public var reasoning: ReasoningLevel {
        get { raw["reasoningLevel", default: .auto] } set { raw["reasoningLevel", default: .auto] = newValue }
    }
    public var search: Bool {
        get { raw["builtInSearch", default: false] } set { raw["builtInSearch", default: false] = newValue }
    }
}

public struct Chat: Sendable, Hashable, Identifiable {
    public var id: ID
    public var assistantID: ID
    public var title: String
    public var nodes: [Node]
    public var isPinned = false
    public var createdAt: Date
    public var updatedAt: Date
    public var systemPrompt: String?
    public var folderID: ID?
    public var config: ChatConfig?

    public init(id: ID = newID(), assistantID: ID, title: String = "", nodes: [Node] = [], folderID: ID? = nil) {
        self.id = id
        self.assistantID = assistantID
        self.title = title
        self.nodes = nodes
        self.folderID = folderID
        createdAt = .now
        updatedAt = .now
    }

    /// The versions being shown
    public var messages: [Message] { nodes.map(\.message) }
    /// User and assistant messages; positions in the memory tools refer to this list
    public var dialogue: [Message] { messages.filter { $0.role == .user || $0.role == .assistant } }
    public var isStarted: Bool { config != nil || !nodes.isEmpty }
    public var isAwaitingApproval: Bool { messages.contains { $0.tools.contains(where: \.isPending) } }

    public func nodeIndex(of messageID: ID) -> Int? {
        nodes.firstIndex { $0.messages.contains { $0.id == messageID } }
    }

    // MARK: Changes

    /// Replaces the message with the same id, or adds a new version, or a new node at the end
    public mutating func upsert(_ message: Message, in nodeID: ID) {
        guard let index = nodes.lastIndex(where: { $0.id == nodeID }) else {
            nodes.append(Node(id: nodeID, messages: [message]))
            return
        }
        if let existing = nodes[index].messages.firstIndex(where: { $0.id == message.id }) {
            nodes[index].messages[existing] = message
        } else {
            nodes[index].messages.append(message)
            nodes[index].selected = nodes[index].messages.count - 1
        }
    }

    public mutating func delete(_ messageID: ID) {
        guard let index = nodeIndex(of: messageID) else { return }
        let left = nodes[index].messages.filter { $0.id != messageID }
        if left.isEmpty {
            nodes.remove(at: index)
        } else {
            nodes[index] = Node(id: nodes[index].id, messages: left, selected: nodes[index].selected)
        }
    }

    /// Adds the edited text as a new version. A summary is changed in place.
    public mutating func edit(_ messageID: ID, _ parts: [Part]) {
        guard let index = nodeIndex(of: messageID),
              let original = nodes[index].messages.first(where: { $0.id == messageID }) else { return }
        var edited = original
        if !original.isCheckpoint {
            edited = Message(role: original.role, parts: parts, modelID: original.modelID)
            edited.modelSlug = original.modelSlug
            edited.modelName = original.modelName
        }
        edited.parts = parts
        upsert(edited, in: nodes[index].id)
    }

    public mutating func select(_ version: Int, in nodeID: ID) {
        guard let index = nodes.firstIndex(where: { $0.id == nodeID }),
              nodes[index].messages.indices.contains(version) else { return }
        nodes[index].selected = version
    }

    @discardableResult
    public mutating func setApproval(_ approval: Approval, tool id: ID) -> Bool {
        guard messages.contains(where: { $0.tools.contains { $0.id == id && $0.isPending } }) else { return false }
        for node in nodes.indices {
            for message in nodes[node].messages.indices {
                nodes[node].messages[message].updateTool(id) { $0.approval = approval }
            }
        }
        return true
    }

    /// Marks tools as cancelled when their chat is stopped before they ran
    public mutating func cancelUnfinishedTools() {
        guard var message = nodes.last?.message else { return }
        for tool in message.tools where !tool.isExecuted {
            message.updateTool(tool.id) {
                $0.output = [.text(#"{"status":"cancelled","error":"Generation cancelled by user before tool execution completed."}"#)]
                if $0.startedAt != nil { $0.finishedAt = $0.finishedAt ?? .now }
            }
        }
        upsert(message, in: nodes[nodes.count - 1].id)
    }

    /// Drops versions left with tool calls that can no longer run, which providers refuse
    mutating func dropBrokenToolCalls(before end: Int? = nil) {
        let end = end ?? nodes.count
        nodes = nodes.enumerated().compactMap { index, node in
            let waiting = node.message.tools.filter { !$0.isExecuted }
            guard index < end, !waiting.isEmpty, !waiting.contains(where: \.canResume) else { return node }
            let left = node.messages.filter { $0.id != node.message.id }
            return left.isEmpty ? nil : Node(id: node.id, messages: left, selected: node.selected - 1)
        }
    }

    public mutating func insertSummary(_ summary: String, after nodeID: ID) -> Bool {
        guard let index = nodes.firstIndex(where: { $0.id == nodeID }) else { return false }
        var checkpoint = Message.user(summary)
        checkpoint.isCheckpoint = true
        nodes.insert(Node(checkpoint), at: index + 1)
        return true
    }

    /// A new chat with everything up to and including a message
    public func fork(at messageID: ID, titles: Set<String>, copyFile: (String) -> String) -> Chat? {
        guard let index = nodeIndex(of: messageID) else { return nil }
        var fork = Chat(assistantID: assistantID, title: Self.forkTitle(title, titles), folderID: folderID)
        fork.systemPrompt = systemPrompt
        fork.config = config
        fork.nodes = nodes.prefix(index + 1).map { node in
            var node = node
            node.id = newID()
            for i in node.messages.indices {
                node.messages[i].parts = node.messages[i].parts.map { $0.mappingFiles(copyFile) }
            }
            return node
        }
        return fork
    }

    /// "Plans" becomes "Plans(1)", and "Plans(1)" becomes "Plans(2)"
    static func forkTitle(_ title: String, _ taken: Set<String>) -> String {
        var base = title
        var number = 1
        if let match = title.firstMatch(of: /\((\d+)\)$/), let n = Int(match.1) {
            base = String(title[..<match.range.lowerBound])
            number = n + 1
        }
        while taken.contains("\(base)(\(number))") { number += 1 }
        return "\(base)(\(number))"
    }

    // MARK: Derived

    /// Tokens in the last request, or nil when a summary has replaced it since
    public var contextTokens: Int? {
        guard let last = messages.last(where: { $0.role == .assistant }) else { return nil }
        if let checkpoint = messages.last(where: \.isCheckpoint), checkpoint.createdAt > last.createdAt { return nil }
        return last.contextTokens
    }

    /// The first line shown under the title in lists
    public var preview: String {
        for message in messages.reversed() where !message.isCheckpoint && (message.role == .user || message.role == .assistant) {
            let line = Self.previewLine(message.text)
            if !line.isEmpty { return line }
        }
        return ""
    }

    static func previewLine(_ text: String) -> String {
        let noise = /```[\w-]*|`|\*\*|__|~~|^[^\S\n]{0,3}#{1,6}\s+|^[^\S\n]{0,3}>[^\S\n]?|!?\[(?<label>[^\]]*)\]\([^)]*\)/
            .anchorsMatchLineEndings()
        let plain = String(text.prefix(2000)).replacing(noise) { $0.output.label.map(String.init) ?? "" }
        return String(plain.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(100))
    }

    public var files: Set<String> { Set(nodes.flatMap { $0.messages.flatMap { $0.parts.flatMap(\.files) } }) }
}

extension ToolCall {
    /// The user has decided, so it can still run
    var canResume: Bool {
        guard !isExecuted else { return false }
        switch approval {
        case .approved, .denied, .answered: return true
        case .auto, .pending: return false
        }
    }
}

extension Part {
    var files: [String] {
        if let tool { return tool.output.flatMap(\.files) }
        return url.map { $0.hasPrefix("file://") ? [$0] : [] } ?? []
    }

    func mappingFiles(_ change: (String) -> String) -> Part {
        var part = self
        if case .tool(var tool) = kind {
            tool.output = tool.output.map { $0.mappingFiles(change) }
            part.kind = .tool(tool)
        } else if let url, url.hasPrefix("file://") {
            part.url = change(url)
        }
        return part
    }
}

// MARK: - Settings as seen from a chat

extension Settings {
    /// The assistant with the model and thinking level fixed on the chat
    public func assistant(of chat: Chat) -> Assistant {
        var assistant = assistant(chat.assistantID)
        if let config = chat.config {
            assistant.modelID = config.modelID
            assistant.reasoning = config.reasoning
        }
        return assistant
    }

    public func model(of chat: Chat) -> Model? {
        let usual = model(assistant(chat.assistantID).modelID ?? chatModelID)
        guard let config = chat.config, var model = model(config.modelID) else { return usual }
        model.tools.removeAll { $0 == .search }
        if config.search { model.tools.append(.search) }
        return model
    }

    /// Fixes the current choices on a chat when it starts, so later changes to the assistant leave it alone
    func bind(_ chat: inout Chat) {
        let model = model(of: chat)
        if var config = chat.config {
            guard let model, model.id != config.modelID else { return }
            config.modelID = model.id
            config.search = model.tools.contains(.search)
            chat.config = config
            return
        }
        var config = ChatConfig()
        config.modelID = model?.id
        config.reasoning = assistant(chat.assistantID).reasoning
        config.search = model?.tools.contains(.search) == true
        chat.config = config
    }
}
