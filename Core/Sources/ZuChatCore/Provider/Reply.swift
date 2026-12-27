import Foundation

/// A reply being put together from a stream. Providers add to it in the order they send.
public struct Reply: Sendable {
    public var parts: [Part] = []
    public var citations: [Citation] = []
    public var usage: Usage?
    public var finishReason: String?
    public var isFinished = false

    /// Where the part started by each provider id is
    private var indices: [String: Int] = [:]
    private var serverInput: [String: String] = [:]

    public init() {}

    public var tools: [ToolCall] { parts.compactMap(\.tool) }
    public var text: String { parts.compactMap(\.text).joined(separator: "\n") }

    mutating func finish() {
        endReasoning()
        isFinished = true
    }

    func index(of id: String) -> Int? { indices[id] }

    private mutating func endReasoning(keeping index: Int? = nil) {
        for i in parts.indices where i != index {
            if case .reasoning(var r) = parts[i].kind, r.finishedAt == nil {
                r.finishedAt = .now
                parts[i].kind = .reasoning(r)
            }
        }
    }

    private mutating func append(_ part: Part, id: String?) -> Int {
        endReasoning()
        parts.append(part)
        if let id { indices[id] = parts.count - 1 }
        return parts.count - 1
    }

    /// Adds to the part with this id or, without one, to the last part if it is of the same kind
    mutating func addText(_ text: String, id: String? = nil, metadata: [String: JSON]? = nil) {
        let index: Int
        if let id, let known = indices[id] {
            index = known
        } else if id == nil, let last = parts.last, last.text != nil {
            index = parts.count - 1
        } else {
            index = append(Part(.text("")), id: id)
        }
        guard case .text(let old) = parts[index].kind else { return }
        parts[index].kind = .text(old + text)
        if let metadata { parts[index].metadata = metadata }
    }

    mutating func addReasoning(
        _ text: String, id: String? = nil, metadata: [String: JSON]? = nil, isSummary: Bool = false
    ) {
        let index: Int
        if let id, let known = indices[id] {
            index = known
        } else if id == nil, let last = parts.last, last.reasoning != nil {
            index = parts.count - 1
        } else {
            index = append(Part(.reasoning(Reasoning("", isSummary: isSummary))), id: id)
        }
        guard case .reasoning(var r) = parts[index].kind else { return }
        r.text += text
        parts[index].kind = .reasoning(r)
        if let metadata { parts[index].metadata = metadata }
    }

    mutating func endReasoning(id: String, metadata: [String: JSON]? = nil) {
        guard let index = indices[id], case .reasoning(var r) = parts[index].kind else { return }
        r.finishedAt = r.finishedAt ?? .now
        parts[index].kind = .reasoning(r)
        if let metadata { parts[index].metadata = metadata }
    }

    mutating func addTool(_ id: String, name: String = "", input: String = "", metadata: [String: JSON]? = nil) {
        let index = parts.lastIndex { $0.tool?.id == id } ?? append(Part(.tool(ToolCall(id: id, name: ""))), id: nil)
        guard case .tool(var tool) = parts[index].kind else { return }
        tool.name += name
        tool.input += input
        parts[index].kind = .tool(tool)
        if let metadata { parts[index].metadata = metadata }
    }

    /// The provider ran one of our tools itself
    mutating func setToolOutput(_ id: String, _ output: String) {
        guard let index = parts.lastIndex(where: { $0.tool?.id == id }), case .tool(var tool) = parts[index].kind
        else { return }
        tool.output = [.text(output)]
        parts[index].kind = .tool(tool)
    }

    mutating func updateServerTool(
        _ id: String, name: String? = nil, input: JSON = .null, output: JSON = .null, status: String? = nil,
        metadata: [String: JSON] = [:]
    ) {
        let index = parts.firstIndex { $0.serverTool?.id == id }
            ?? append(Part(.serverTool(ServerTool(id: id, name: name ?? ""))), id: nil)
        guard case .serverTool(var tool) = parts[index].kind else { return }
        if let name, !name.isEmpty { tool.name = name }
        if !input.isNull { tool.input = input }
        if !output.isNull { tool.output = output }
        if let status { tool.status = status }
        parts[index].kind = .serverTool(tool)
        if !metadata.isEmpty { parts[index].metadata = (parts[index].metadata ?? [:]).merging(metadata) { $1 } }
    }

    mutating func addServerToolInput(_ id: String, _ text: String) { serverInput[id, default: ""] += text }

    mutating func endServerToolInput(_ id: String) {
        guard let text = serverInput.removeValue(forKey: id), !text.isBlank else { return }
        updateServerTool(id, input: (try? JSON(parsing: text)) ?? .string(text))
    }

    /// A whole image; a later one with the same id replaces it
    mutating func setImage(_ url: String, id: String? = nil, metadata: [String: JSON]? = nil) {
        if let id, let known = indices[id] {
            parts[known].kind = .image(url)
        } else if !parts.contains(where: { $0.imageURL == url }) {
            _ = append(Part(.image(url), metadata: metadata), id: id)
        }
    }

    mutating func cite(_ new: [Citation]) {
        for citation in new where !citations.contains(citation) { citations.append(citation) }
    }

    mutating func update(_ usage: Usage?) {
        if let usage { self.usage = (self.usage ?? Usage()).updated(with: usage) }
    }
}
