import Foundation

/// A reply being put together from a stream, in the order its pieces are sent
public struct Reply: Sendable {
    public var parts: [Part] = []
    public var citations: [Citation] = []
    public var usage: Usage?
    public var finishReason: String?
    public var isFinished = false

    public init() {}

    public var tools: [ToolCall] { parts.compactMap(\.tool) }
    public var text: String { parts.compactMap(\.text).joined(separator: "\n") }

    mutating func finish() {
        endReasoning()
        isFinished = true
    }

    private mutating func endReasoning() {
        for i in parts.indices {
            if case .reasoning(var r) = parts[i].kind, r.finishedAt == nil {
                r.finishedAt = .now
                parts[i].kind = .reasoning(r)
            }
        }
    }

    /// The next part ends the thinking before it
    private mutating func append(_ part: Part) {
        endReasoning()
        parts.append(part)
    }

    /// Adds to the last part if it is text too
    mutating func addText(_ text: String) {
        if parts.last?.text == nil { append(Part(.text(""))) }
        guard let index = parts.indices.last, case .text(let old) = parts[index].kind else { return }
        parts[index].kind = .text(old + text)
    }

    mutating func addReasoning(_ text: String, metadata: [String: JSON]? = nil) {
        if parts.last?.reasoning == nil { append(Part(.reasoning(Reasoning("")))) }
        guard let index = parts.indices.last, case .reasoning(var r) = parts[index].kind else { return }
        r.text += text
        parts[index].kind = .reasoning(r)
        if let metadata { parts[index].metadata = metadata }
    }

    mutating func addTool(_ id: String, name: String = "", input: String = "") {
        if !parts.contains(where: { $0.tool?.id == id }) { append(Part(.tool(ToolCall(id: id, name: "")))) }
        guard let index = parts.lastIndex(where: { $0.tool?.id == id }), case .tool(var tool) = parts[index].kind else { return }
        tool.name += name
        tool.input += input
        parts[index].kind = .tool(tool)
    }

    mutating func addImage(_ url: String) {
        if !parts.contains(where: { $0.imageURL == url }) { append(Part(.image(url))) }
    }

    mutating func cite(_ new: [Citation]) {
        for citation in new where !citations.contains(citation) { citations.append(citation) }
    }

    mutating func update(_ usage: Usage) { self.usage = (self.usage ?? Usage()).updated(with: usage) }
}
