import Foundation

/// The OpenAI Responses API
extension Client {
    func responses(
        _ messages: [Message], _ parameters: Parameters, _ update: (Reply) async -> Void
    ) async throws -> Reply {
        let request = HTTPRequest(
            provider.baseURL + provider.responsesPath,
            headers: headers(session: parameters.sessionID),
            body: responsesBody(messages, parameters)
        )
        var decoder = ResponsesDecoder()
        if parameters.streams {
            return try await stream(request, update) { try decoder.accept($0, &$1) }
        }
        var reply = Reply()
        let json = try await transport.json(request)
        if !json["error"].isNull { throw APIError(json: json["error"]) }
        for (index, item) in (json["output"].array ?? []).enumerated() { decoder.finish(item, index, &reply) }
        decoder.end(json, &reply)
        reply.finish()
        await update(reply)
        return reply
    }

    func responsesBody(_ messages: [Message], _ p: Parameters) -> JSON {
        let model = p.model
        var body: [String: JSON] = [
            "model": .string(model.slug), "stream": .bool(p.streams), "store": false,
            "prompt_cache_key": .string(p.sessionID),
            "input": .array(messages.filter { $0.role != .system && $0.isSendable }.flatMap(responsesItems)),
        ]
        if model.allowsSampling {
            body["temperature"] = p.temperature.map(JSON.double)
            body["top_p"] = p.topP.map(JSON.double)
        }
        body["max_output_tokens"] = p.maxTokens.map(JSON.int)
        if let system = messages.first(where: { $0.role == .system }) { body["instructions"] = .string(system.text) }
        if model.can(.reasoning) {
            let isVolcengine = provider.host == "ark.cn-beijing.volces.com"
            var reasoning: [String: JSON] = isVolcengine ? [:] : ["summary": "auto"]
            if p.reasoning != .auto { reasoning["effort"] = .string(p.reasoning.effort) }
            if !reasoning.isEmpty { body["reasoning"] = .object(reasoning) }
            if !isVolcengine { body["include"] = ["reasoning.encrypted_content"] }
        }
        var tools: [JSON] = p.usableTools.map { tool in
            // Without strict = false every optional field becomes required
            ["type": "function", "name": .string(tool.name), "description": .string(tool.description),
             "parameters": tool.schema, "strict": false]
        }
        if model.tools.contains(.search) { tools.append(["type": "web_search"]) }
        if model.tools.contains(.imageGeneration) { tools.append(["type": "image_generation"]) }
        if !tools.isEmpty { body["tools"] = .array(tools) }
        return .object(body)
    }

    private func responsesItems(_ message: Message) -> [JSON] {
        guard message.role == .assistant else { return responsesMessage(message.role, message.parts) }
        var items: [JSON] = []
        var text: [Part] = []
        func flush() {
            items += responsesMessage(.assistant, text)
            text = []
        }
        for group in PartGroup.split(message.parts) {
            switch group {
            case .content(let parts):
                var sent = Set<String>()
                for part in parts {
                    switch part.kind {
                    case .text: text.append(part)
                    case .image:
                        flush()
                        items += responsesMessage(.user, [part])
                    case .reasoning:
                        let id = part.metadata?["reasoning_id"]?.string
                        if let id, !sent.insert(id).inserted { continue }
                        flush()
                        let same = id == nil ? [part] : parts.filter { $0.metadata?["reasoning_id"]?.string == id }
                        items.append(reasoningItem(id, same, encrypted: part.metadata?["encrypted_content"]))
                    case .serverTool(let tool):
                        let meta = part.metadata ?? [:]
                        guard meta["server_tool_protocol"]?.string == "openai_responses",
                              let call = meta["server_tool_call"], tool.isFinished else { continue }
                        flush()
                        items.append(call)
                    default: break
                    }
                }
            case .tools(let parts):
                flush()
                let tools = parts.compactMap(\.tool)
                items += tools.map { tool in
                    ["type": "function_call", "call_id": .string(tool.id), "name": .string(tool.name),
                     "arguments": .string(tool.arguments.text)]
                }
                items += tools.map { tool in
                    let hasImage = tool.output.contains { $0.imageURL != nil }
                    return ["type": "function_call_output", "call_id": .string(tool.id),
                            "output": hasImage ? .array(tool.output.compactMap { responsesContent($0, "input_text") })
                                : .string(tool.outputText)]
                }
            }
        }
        flush()
        return items
    }

    private func reasoningItem(_ id: String?, _ parts: [Part], encrypted: JSON?) -> JSON {
        func blocks(_ type: String, summary: Bool) -> JSON {
            .array(parts.compactMap(\.reasoning).filter { $0.isSummary == summary && !$0.text.isEmpty }
                .map { ["type": .string(type), "text": .string($0.text)] })
        }
        var item: [String: JSON] = ["type": "reasoning", "summary": blocks("summary_text", summary: true)]
        if let id { item["id"] = .string(id) }
        if let encrypted {
            item["encrypted_content"] = encrypted
        } else {
            let content = blocks("reasoning_text", summary: false)
            if content.array?.isEmpty == false { item["content"] = content }
        }
        return .object(item)
    }

    private func responsesMessage(_ role: Role, _ parts: [Part]) -> [JSON] {
        let usable = parts.filter { $0.text != nil || $0.imageURL != nil }
        guard !usable.isEmpty else { return [] }
        let content: JSON = usable.count == 1 && usable[0].text != nil
            ? .string(usable[0].text ?? "")
            : .array(usable.compactMap { responsesContent($0, role == .assistant ? "output_text" : "input_text") })
        return [["role": .string(role.rawValue), "content": content]]
    }

    private func responsesContent(_ part: Part, _ textType: String) -> JSON? {
        if let text = part.text { return ["type": .string(textType), "text": .string(text)] }
        guard let url = part.imageURL else { return nil }
        return imageURL(url).map { ["type": "input_image", "image_url": .string($0)] }
            ?? ["type": "input_text", "text": "[Image is no longer available]"]
    }
}

struct ResponsesDecoder {
    private var callIDs: [String: String] = [:]
    private var callIDsByIndex: [Int: String] = [:]
    private var reasoning: [String: [String: JSON]] = [:]

    mutating func accept(_ event: ServerEvent, _ reply: inout Reply) throws -> Bool {
        if event.data == "[DONE]" { return true }
        let json = try JSON(parsing: event.data)
        let item = json["item"]
        let itemID = json["item_id"].string
        let index = json["output_index"].int
        let delta = json["delta"].string ?? ""
        switch json["type"].string ?? event.name ?? "" {
        case "response.output_text.delta":
            reply.addText(delta, id: "\(itemID ?? "text"):\(json["content_index"].int ?? 0)")
        case "response.reasoning_summary_text.delta":
            reply.addReasoning(delta, id: "\(itemID ?? ""):summary:\(json["summary_index"].int ?? 0)",
                               metadata: itemID.flatMap { reasoning[$0] }, isSummary: true)
        case "response.reasoning_text.delta":
            reply.addReasoning(delta, id: "\(itemID ?? ""):content:\(json["content_index"].int ?? 0)",
                               metadata: itemID.flatMap { reasoning[$0] })
        case "response.output_item.added":
            let id = item["id"].string ?? item["call_id"].string ?? ""
            switch item["type"].string ?? "" {
            case "function_call":
                let call = item["call_id"].string ?? id
                callIDs[id] = call
                if let index { callIDsByIndex[index] = call }
                reply.addTool(call, name: item["name"].string ?? "", input: item["arguments"].string ?? "")
            case "reasoning": reasoning[id] = Self.metadata(item)
            case let type where Self.isServerTool(type): Self.update(item, &reply)
            default: break
            }
        case "response.output_item.done": finish(item, index, &reply)
        case "response.function_call_arguments.delta":
            if let call = call(json, itemID, index) { reply.addTool(call, input: delta) }
        case "response.function_call_arguments.done":
            // Some gateways send the arguments only here
            if let call = call(json, itemID, index), reply.tools.first(where: { $0.id == call })?.input.isEmpty != false {
                reply.addTool(call, input: json["arguments"].string ?? "")
            }
        case "response.image_generation_call.partial_image":
            if let data = json["partial_image_b64"].string { reply.setImage("data:image/png;base64,\(data)", id: itemID) }
        case "response.completed", "response.incomplete":
            end(json["response"], &reply)
            return true
        case "response.failed": throw APIError(json: json["response"]["error"].isNull ? json : json["response"]["error"])
        case "error": throw APIError(json: json)
        case let type:
            // Progress such as response.web_search_call.searching
            let words = type.split(separator: ".")
            if words.count == 3, let itemID, Self.isServerTool(String(words[1])) {
                let status = words[2] == "completed" ? "completed" : words[2] == "failed" ? "failed" : "in_progress"
                reply.updateServerTool(itemID, name: String(words[1].dropLast(5)), status: status)
            }
        }
        return false
    }

    private func call(_ json: JSON, _ itemID: String?, _ index: Int?) -> String? {
        itemID.map { callIDs[$0] ?? $0 } ?? json["call_id"].string ?? index.flatMap { callIDsByIndex[$0] }
    }

    /// A complete output item, from the end of a stream or a reply that was not streamed
    mutating func finish(_ item: JSON, _ index: Int?, _ reply: inout Reply) {
        let id = item["id"].string ?? item["call_id"].string ?? "item-\(index ?? 0)"
        switch item["type"].string ?? "" {
        case "message":
            for (i, block) in (item["content"].array ?? []).enumerated() {
                let key = "\(id):\(i)"
                if let text = block["text"].string, !reply.has(key) { reply.addText(text, id: key) }
                reply.cite((block["annotations"].array ?? []).compactMap {
                    guard let url = $0["url"].string else { return nil }
                    return Citation(title: $0["title"].string ?? url, url: url)
                })
            }
        case "reasoning":
            let metadata = Self.metadata(item)
            var keys: [String] = []
            for (kind, blocks) in [("summary", item["summary"]), ("content", item["content"])] {
                for (i, block) in (blocks.array ?? []).enumerated() {
                    let key = "\(id):\(kind):\(i)"
                    if !reply.has(key) { reply.addReasoning(block["text"].string ?? "", id: key, isSummary: kind == "summary") }
                    keys.append(key)
                }
            }
            // The encrypted thinking must be sent back even when there is nothing to show
            if keys.isEmpty {
                keys = ["\(id):summary:0", "\(id):content:0"].filter(reply.has)
                if keys.isEmpty {
                    keys = ["\(id):empty"]
                    reply.addReasoning("", id: keys[0])
                }
            }
            for key in keys { reply.endReasoning(id: key, metadata: metadata) }
            reasoning[id] = nil
        case "function_call":
            let call = item["call_id"].string ?? id
            if !reply.tools.contains(where: { $0.id == call && !$0.name.isEmpty }) {
                reply.addTool(call, name: item["name"].string ?? "")
            }
            if reply.tools.first(where: { $0.id == call })?.input.isEmpty == true {
                reply.addTool(call, input: item["arguments"].string ?? "")
            }
        case "function_call_output":
            let output = item["output"].string
                ?? (item["output"].array ?? []).compactMap { $0["text"].string }.joined(separator: "\n")
            reply.setToolOutput(item["call_id"].string ?? id, output)
        case "image_generation_call":
            if let data = item["result"].string?.nonBlank { reply.setImage("data:image/png;base64,\(data)", id: id) }
        case let type where Self.isServerTool(type): Self.update(item, &reply, done: true)
        default: break
        }
    }

    func end(_ response: JSON, _ reply: inout Reply) {
        reply.finishReason = response["incomplete_details"]["reason"].string ?? response["status"].string
        let usage = response["usage"]
        guard usage.object != nil else { return }
        reply.update(Usage(
            prompt: usage["input_tokens"].int ?? 0, completion: usage["output_tokens"].int ?? 0,
            cached: usage["input_tokens_details"]["cached_tokens"].int ?? 0, cost: usage["cost"].double
        ))
    }

    private static func metadata(_ item: JSON) -> [String: JSON] {
        JSON.fields(["reasoning_id": item["id"], "encrypted_content": item["encrypted_content"]]).object ?? [:]
    }

    private static func isServerTool(_ type: String) -> Bool {
        type.hasSuffix("_call") && ![
            "function_call", "custom_tool_call", "computer_call", "local_shell_call", "shell_call", "image_generation_call",
        ].contains(type)
    }

    private static func update(_ item: JSON, _ reply: inout Reply, done: Bool = false) {
        let type = item["type"].string ?? ""
        var input = item["action"]
        if input.isNull {
            let rest = (item.object ?? [:]).filter { !["type", "id", "status", "result", "output"].contains($0.key) }
            if !rest.isEmpty { input = .object(rest) }
        }
        let status: String = switch item["status"].string {
        case "failed", "incomplete", "cancelled": "failed"
        case "completed": "completed"
        default: done ? "completed" : "in_progress"
        }
        reply.updateServerTool(
            item["id"].string ?? "", name: String(type.dropLast(5)), input: input,
            output: item["output"].isNull ? item["result"] : item["output"], status: status,
            metadata: ["server_tool_protocol": "openai_responses", "server_tool_call": item]
        )
    }
}

extension Reply {
    func has(_ id: String) -> Bool { index(of: id) != nil }
}
