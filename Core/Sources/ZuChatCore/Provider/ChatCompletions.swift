import Foundation

/// Chat Completions, as OpenRouter speaks it
extension Client {
    /// Sends the messages; `update` is called with the reply so far. Returns the finished reply.
    public func reply(
        to messages: [Message], _ parameters: Parameters, update: (Reply) async -> Void = { _ in }
    ) async throws -> Reply {
        let request = HTTPRequest(
            OpenRouter.api + "/chat/completions",
            headers: headers(session: parameters.sessionID),
            body: chatBody(messages, parameters)
        )
        var decoder = ChatDecoder()
        if parameters.streams {
            return try await stream(request, update) { try decoder.accept($0.data, &$1) }
        }
        var reply = Reply()
        try decoder.accept(await transport.json(request), &reply)
        reply.finish()
        await update(reply)
        return reply
    }

    func chatBody(_ messages: [Message], _ p: Parameters) -> JSON {
        let model = p.model
        var body: [String: JSON] = [
            "model": .string(model.slug),
            "messages": .array(messages.filter(\.isSendable).flatMap { chatMessages($0, model) }),
            "stream": .bool(p.streams),
            "session_id": .string(p.sessionID),
        ]
        if model.allowsSampling {
            body["temperature"] = p.temperature.map(JSON.double)
            body["top_p"] = p.topP.map(JSON.double)
        }
        body["max_tokens"] = p.maxTokens.map(JSON.int)
        if p.streams { body["stream_options"] = ["include_usage": true] }
        if model.output.contains(.image) { body["modalities"] = ["image", "text"] }
        if model.can(.reasoning) { body["reasoning"] = p.reasoning == .auto ? ["enabled": true] : ["effort": .string(p.reasoning.effort)] }
        if !p.usableTools.isEmpty {
            body["tools"] = .array(p.usableTools.map { tool in
                ["type": "function", "function": [
                    "name": .string(tool.name), "description": .string(tool.description), "parameters": tool.schema,
                ]]
            })
        }
        var result = JSON.object(body)
        result.markForCache(model, p.caching)
        return result
    }

    private func chatMessages(_ message: Message, _ model: Model) -> [JSON] {
        guard message.role == .assistant else {
            return [["role": .string(message.role.rawValue), "content": chatContent(message.parts)]]
        }
        var result: [JSON] = []
        var content: [Part] = []
        var reasoning: Part?
        func flush(_ tools: [ToolCall]) {
            defer { content = []; reasoning = nil }
            if let message = chatAssistant(content, reasoning, tools) { result.append(message) }
        }
        for group in PartGroup.split(message.parts) {
            switch group {
            case .content(let parts):
                if let r = parts.first(where: { $0.reasoning != nil }) { reasoning = r }
                content += parts.filter { $0.text != nil || $0.imageURL != nil }
            case .tools(let parts):
                let tools = parts.compactMap(\.tool)
                flush(tools)
                for tool in tools {
                    result.append([
                        "role": "tool", "tool_call_id": .string(tool.id),
                        "content": chatToolResult(tool, seesImages: model.input.contains(.image)),
                    ])
                }
            }
        }
        flush([])
        return result
    }

    private func chatAssistant(_ content: [Part], _ reasoning: Part?, _ tools: [ToolCall]) -> JSON? {
        let details = reasoning?.metadata?["openrouter_reasoning_details"]?.array ?? []
        let thinking = reasoning?.reasoning?.text ?? ""
        let content = content.filter(\.isUserContent)
        guard !content.isEmpty || !tools.isEmpty || !thinking.isBlank || !details.isEmpty else { return nil }
        var message: [String: JSON] = ["role": "assistant"]
        message["content"] = content.isEmpty ? "" : chatContent(content)
        if !details.isEmpty {
            message["reasoning_details"] = .array(details)
        } else if !thinking.isBlank {
            message["reasoning_content"] = .string(thinking)
        }
        if !tools.isEmpty {
            message["tool_calls"] = .array(tools.map { tool in
                ["id": .string(tool.id), "type": "function", "function": [
                    "name": .string(tool.name), "arguments": .string(tool.arguments.text),
                ]]
            })
        }
        return .object(message)
    }

    private func chatContent(_ parts: [Part]) -> JSON {
        let usable = parts.filter { $0.text != nil || $0.url != nil }
        if usable.count == 1, let text = usable[0].text { return .string(text) }
        return .array(usable.compactMap { part in
            switch part.kind {
            case .text(let text): ["type": "text", "text": .string(text)]
            case .image(let url):
                imageURL(url).map { ["type": "image_url", "image_url": ["url": .string($0)]] }
                    ?? ["type": "text", "text": "[Image is no longer available]"]
            // OpenRouter passes recordings and videos on to models that accept them
            case .audio(let url):
                media(url).map { m in
                    let format = m.mime.contains("wav") ? "wav" : m.mime.contains("mp4") || m.mime.contains("m4a") ? "m4a" : "mp3"
                    return ["type": "input_audio", "input_audio": ["data": .string(m.base64), "format": .string(format)]]
                }
            case .video(let url): media(url).map { ["type": "video_url", "video_url": ["url": .string($0.dataURL)]] }
            default: nil
            }
        })
    }

    func imageURL(_ url: String) -> String? { url.hasPrefix("http") ? url : media(url)?.dataURL }

    private func chatToolResult(_ tool: ToolCall, seesImages: Bool) -> JSON {
        if seesImages, tool.output.contains(where: { $0.imageURL != nil }) { return chatContent(tool.output) }
        return .string(tool.output.compactMap {
            $0.text ?? ($0.imageURL != nil ? "[Image output omitted: current model does not support image input]" : nil)
        }.joined(separator: "\n"))
    }
}

extension Model {
    /// The slug without the maker, such as "gpt-5-mini"
    var baseSlug: String { (slug.split(separator: "/").last.map(String.init) ?? slug).lowercased() }

    /// Some reasoning models reject temperature and top P
    var allowsSampling: Bool {
        let slug = baseSlug
        if slug.contains("gpt-5"), !slug.contains("gpt-5."), !slug.contains("chat") { return false }
        if slug.contains("kimi-k2.5") || slug.contains("kimi-k2.6") || slug.contains("kimi-k3") { return false }
        return slug.wholeMatch(of: /o\d+(-.*)?/) == nil
    }
}

struct ChatDecoder {
    private var toolIDs: [Int: String] = [:]
    private var details: [Int: JSON] = [:]

    mutating func accept(_ data: String, _ reply: inout Reply) throws -> Bool {
        if data.trimmed == "[DONE]" { return true }
        for line in data.split(separator: "\n") where !line.isBlank {
            // Lines such as `data: null` can be in the stream
            let json = try JSON(parsing: String(line))
            if json.object != nil { try accept(json, &reply) }
        }
        return false
    }

    mutating func accept(_ json: JSON, _ reply: inout Reply) throws {
        if !json["error"].isNull { throw APIError(json: json["error"]) }
        let choice = json["choices"][0]
        if !choice["error"].isNull { throw APIError(json: choice["error"]) }
        let message = choice["delta"].object != nil ? choice["delta"] : choice["message"]
        let thinking = message["reasoning"].string ?? message["reasoning_content"].string ?? ""
        let metadata = merge(message["reasoning_details"].array)
        if !thinking.isEmpty || metadata != nil { reply.addReasoning(thinking, metadata: metadata) }
        if let text = message["content"].string, !text.isEmpty { reply.addText(text) }

        for image in message["images"].array ?? [] {
            if let url = image["image_url"]["url"].string { reply.addImage(url) }
        }
        reply.cite((message["annotations"].array ?? []).compactMap {
            guard $0["type"].string == "url_citation", let url = $0["url_citation"]["url"].string else { return nil }
            return Citation(title: $0["url_citation"]["title"].string ?? url, url: url)
        })
        for (position, call) in (message["tool_calls"].array ?? []).enumerated() {
            let index = call["index"].int ?? position
            let isNew = call["id"].string?.nonBlank != nil && call["id"].string != toolIDs[index]
            let id = call["id"].string?.nonBlank ?? toolIDs[index] ?? "\(json["id"].string ?? "reply"):tool-\(index)"
            toolIDs[index] = id
            let known = !isNew && reply.tools.contains { $0.id == id && !$0.name.isEmpty }
            // The name counts once, also when it comes with every piece
            reply.addTool(id, name: known ? "" : call["function"]["name"].string ?? "",
                          input: call["function"]["arguments"].string ?? "")
        }
        if let reason = choice["finish_reason"].string { reply.finishReason = reason }
        let usage = json["usage"]
        if usage.object != nil {
            reply.update(Usage(
                prompt: usage["prompt_tokens"].int ?? 0,
                completion: usage["completion_tokens"].int ?? 0,
                cached: usage["prompt_tokens_details"]["cached_tokens"].int ?? 0,
                cost: usage["cost"].double
            ))
        }
    }

    /// OpenRouter's reasoning details come in pieces by index and must be sent back whole
    private mutating func merge(_ incoming: [JSON]?) -> [String: JSON]? {
        guard let incoming, !incoming.isEmpty else { return nil }
        for (position, piece) in incoming.enumerated() {
            let index = piece["index"].int ?? position
            guard let old = details[index]?.object else { details[index] = piece; continue }
            details[index] = .object(old.merging(piece.object ?? [:]) { old, new in new.isNull ? old : new })
            for key in ["text", "summary", "data", "signature"] {
                if let before = old[key]?.string, let more = piece[key].string {
                    details[index]?.set(key, .string(before + more))
                }
            }
        }
        return ["openrouter_reasoning_details": .array(details.sorted { $0.key < $1.key }.map(\.value))]
    }
}
