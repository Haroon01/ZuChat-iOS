import Foundation

/// The Anthropic Messages API
extension Client {
    private static var maxPauses: Int { 5 }

    func claude(
        _ messages: [Message], _ parameters: Parameters, _ update: (Reply) async -> Void
    ) async throws -> Reply {
        var parameters = parameters
        // The stream carries the same content; the caller only sees the end when streaming is off
        let shows = parameters.streams
        parameters.streams = true
        var messages = messages
        var whole = Reply()
        for pause in 0...Self.maxPauses {
            let request = HTTPRequest(
                provider.baseURL + "/messages",
                headers: headers(session: parameters.sessionID),
                body: claudeBody(messages, parameters)
            )
            var decoder = ClaudeDecoder(offset: whole.nextServerToolIndex)
            let before = whole
            let reply = try await stream(request, { if shows { await update(before.followed(by: $0)) } }) {
                try decoder.accept($0, &$1)
            }
            whole = before.followed(by: reply)
            // Long server tool runs pause; sending the reply back as it is continues them
            guard reply.finishReason == "pause_turn", pause < Self.maxPauses else { break }
            messages = messages.filter { $0.id != "paused" } + [Message(id: "paused", role: .assistant, parts: whole.parts)]
        }
        await update(whole)
        return whole
    }

    private var cacheControl: JSON {
        provider.cacheOneHour ? ["type": "ephemeral", "ttl": "1h"] : ["type": "ephemeral"]
    }

    func claudeBody(_ messages: [Message], _ p: Parameters) -> JSON {
        let caches = provider.promptCaching
        var body: [String: JSON] = [
            "model": .string(p.model.slug), "stream": .bool(p.streams), "max_tokens": .int(p.maxTokens ?? 64000),
        ]
        var turns = messages.filter { $0.role != .system && $0.isSendable }.flatMap(claudeTurns)
        if caches {
            body["cache_control"] = cacheControl
            // The user message before the last one: everything up to it was in the previous request
            let users = turns.indices.filter { i in
                turns[i]["role"].string == "user"
                    && turns[i]["content"].array?.contains { $0["type"].string == "tool_result" } == false
            }
            if users.count >= 2, var blocks = turns[users[users.count - 2]]["content"].array, !blocks.isEmpty {
                blocks[blocks.count - 1].set("cache_control", cacheControl)
                turns[users[users.count - 2]].set("content", .array(blocks))
            }
        }
        body["messages"] = .array(turns)
        if p.reasoning == .off { body["temperature"] = p.temperature.map(JSON.double) }
        body["top_p"] = p.topP.map(JSON.double)
        if let system = messages.first(where: { $0.role == .system })?.parts.compactMap(\.text), !system.isEmpty {
            var blocks: [JSON] = system.map { ["type": "text", "text": .string($0)] }
            if caches { blocks[blocks.count - 1].set("cache_control", cacheControl) }
            body["system"] = .array(blocks)
        }
        if p.model.can(.reasoning) {
            body["thinking"] = p.reasoning == .off ? ["type": "disabled"] : ["type": "adaptive", "display": "summarized"]
            if p.reasoning != .off, p.reasoning != .auto { body["output_config"] = ["effort": .string(p.reasoning.effort)] }
        }
        var tools: [JSON] = p.usableTools.map {
            ["name": .string($0.name), "description": .string($0.description), "input_schema": $0.schema]
        }
        if p.model.tools.contains(.search) { tools.append(["type": "web_search_20250305", "name": "web_search"]) }
        if !tools.isEmpty {
            if caches { tools[tools.count - 1].set("cache_control", cacheControl) }
            body["tools"] = .array(tools)
        }
        return .object(body)
    }

    private func claudeTurns(_ message: Message) -> [JSON] {
        guard message.role == .assistant else {
            return [["role": "user", "content": .array(message.parts.compactMap(claudeBlock))]]
        }
        var turns: [JSON] = []
        var blocks: [JSON] = []
        for group in PartGroup.split(message.parts) {
            switch group {
            case .content(let parts): blocks += claudeBlocks(parts)
            case .tools(let parts):
                let tools = parts.compactMap(\.tool)
                blocks += tools.map {
                    ["type": "tool_use", "id": .string($0.id), "name": .string($0.name), "input": $0.arguments]
                }
                turns.append(["role": "assistant", "content": .array(blocks)])
                blocks = []
                turns.append(["role": "user", "content": .array(tools.map { tool in
                    ["type": "tool_result", "tool_use_id": .string(tool.id),
                     "content": .array(tool.output.compactMap(claudeBlock))]
                })])
            }
        }
        if !blocks.isEmpty { turns.append(["role": "assistant", "content": .array(blocks)]) }
        return turns
    }

    /// The calls and results of server tools go back in the order they came
    private func claudeBlocks(_ parts: [Part]) -> [JSON] {
        var result: [JSON] = []
        var waiting: [(index: Int, block: JSON)] = []
        func flush() {
            result += waiting.sorted { $0.index < $1.index }.map(\.block)
            waiting = []
        }
        for part in parts {
            guard case .serverTool(let tool) = part.kind else {
                flush()
                if let block = claudeBlock(part) { result.append(block) }
                continue
            }
            let meta = part.metadata ?? [:]
            guard meta["server_tool_protocol"]?.string == "anthropic_messages",
                  var call = meta["server_tool_call"], let output = meta["server_tool_result"] else { continue }
            if !tool.input.isNull { call.set("input", tool.input) }
            waiting.append((meta["server_tool_call_index"]?.int ?? 0, call))
            waiting.append((meta["server_tool_result_index"]?.int ?? .max, output))
        }
        flush()
        return result
    }

    private func claudeBlock(_ part: Part) -> JSON? {
        switch part.kind {
        case .text(let text): return text.isBlank ? nil : ["type": "text", "text": .string(text)]
        case .image(let url):
            if url.hasPrefix("http") { return ["type": "image", "source": ["type": "url", "url": .string(url)]] }
            guard let m = media(url) else { return ["type": "text", "text": "[Image is no longer available]"] }
            return ["type": "image", "source": ["type": "base64", "media_type": .string(m.mime), "data": .string(m.base64)]]
        case .reasoning(let r):
            if let data = part.metadata?["claude_redacted_data"] { return ["type": "redacted_thinking", "data": data] }
            // Thinking from other providers has no signature and would be refused
            guard let signature = part.metadata?["signature"] else { return nil }
            return ["type": "thinking", "thinking": .string(r.text), "signature": signature]
        default: return nil
        }
    }
}

extension Reply {
    var nextServerToolIndex: Int {
        (parts.flatMap { part in
            [part.metadata?["server_tool_call_index"]?.int, part.metadata?["server_tool_result_index"]?.int].compactMap { $0 }
        }.max() ?? -1) + 1
    }

    func followed(by next: Reply) -> Reply {
        guard !parts.isEmpty || usage != nil else { return next }
        var result = next
        result.parts = parts
        for part in next.parts {
            // A result that arrives after a pause belongs to the call before it
            if let tool = part.serverTool, result.parts.contains(where: { $0.serverTool?.id == tool.id }) {
                result.updateServerTool(tool.id, input: tool.input, output: tool.output, status: tool.status,
                                        metadata: part.metadata ?? [:])
            } else {
                result.parts.append(part)
            }
        }
        result.citations = citations
        result.cite(next.citations)
        if let usage { result.usage = usage + (next.usage ?? Usage()) }
        return result
    }
}

struct ClaudeDecoder {
    private struct Block { var kind: String; var id: String; var metadata: [String: JSON]? }
    private var blocks: [Int: Block] = [:]
    private let offset: Int

    init(offset: Int = 0) { self.offset = offset }

    mutating func accept(_ event: ServerEvent, _ reply: inout Reply) throws -> Bool {
        if event.data == "[DONE]" { return true }
        let json = try JSON(parsing: event.data)
        let index = json["index"].int ?? 0
        switch event.name ?? json["type"].string ?? "" {
        case "error": throw APIError(json: json["error"].isNull ? json : json["error"])
        case "content_block_start": start(json["content_block"], index, &reply)
        case "content_block_delta": delta(json["delta"], index, &reply)
        case "content_block_stop":
            guard let block = blocks.removeValue(forKey: index) else { break }
            if block.kind.hasSuffix("thinking") { reply.endReasoning(id: block.id, metadata: block.metadata) }
            reply.endServerToolInput(block.id)
        case "message_stop": return true
        default: break
        }
        if let reason = json["delta"]["stop_reason"].string { reply.finishReason = reason }
        let usage = json["usage"].object != nil ? json["usage"] : json["message"]["usage"]
        if usage.object != nil {
            let cached = usage["cache_read_input_tokens"].int ?? 0
            reply.update(Usage(
                prompt: (usage["input_tokens"].int ?? 0) + cached + (usage["cache_creation_input_tokens"].int ?? 0),
                completion: usage["output_tokens"].int ?? 0, cached: cached, cost: usage["cost"].double
            ))
        }
        return false
    }

    private mutating func start(_ content: JSON, _ index: Int, _ reply: inout Reply) {
        let kind = content["type"].string ?? ""
        let id = content["id"].string ?? content["tool_use_id"].string ?? "block-\(index)"
        var block = Block(kind: kind, id: id)
        switch kind {
        case "text": reply.addText(content["text"].string ?? "", id: id)
        case "thinking":
            block.metadata = content["signature"].string?.nonBlank.map { ["signature": .string($0)] }
            reply.addReasoning(content["thinking"].string ?? "", id: id, metadata: block.metadata)
        case "redacted_thinking":
            block.metadata = ["claude_redacted_data": content["data"]]
            reply.addReasoning("", id: id, metadata: block.metadata)
        case "tool_use":
            let input = content["input"].object?.isEmpty == false ? content["input"].text : ""
            reply.addTool(id, name: content["name"].string ?? "", input: input)
        case _ where kind.hasSuffix("_tool_use"):
            reply.updateServerTool(id, name: content["name"].string, input: content["input"], metadata: [
                "server_tool_protocol": "anthropic_messages", "server_tool_call": content,
                "server_tool_call_index": .int(index + offset),
            ])
        case _ where kind.hasSuffix("_tool_result"):
            let output = content["content"]
            let failed = output["type"].string?.hasSuffix("_error") == true
            reply.updateServerTool(id, output: output, status: failed ? "failed" : "completed", metadata: [
                "server_tool_protocol": "anthropic_messages", "server_tool_result": content,
                "server_tool_result_index": .int(index + offset),
            ])
            block.kind = "result"
        default: break
        }
        blocks[index] = block
    }

    private mutating func delta(_ delta: JSON, _ index: Int, _ reply: inout Reply) {
        guard let block = blocks[index] else { return }
        switch delta["type"].string {
        case "text_delta": reply.addText(delta["text"].string ?? "", id: block.id)
        case "thinking_delta": reply.addReasoning(delta["thinking"].string ?? "", id: block.id)
        case "signature_delta":
            let signature = (block.metadata?["signature"]?.string ?? "") + (delta["signature"].string ?? "")
            blocks[index]?.metadata = ["signature": .string(signature)]
        case "input_json_delta":
            let text = delta["partial_json"].string ?? ""
            if block.kind == "tool_use" { reply.addTool(block.id, input: text) }
            else { reply.addServerToolInput(block.id, text) }
        case "citations_delta":
            if let url = delta["citation"]["url"].string {
                reply.cite([Citation(title: delta["citation"]["title"].string ?? url, url: url)])
            }
        default: break
        }
    }
}
