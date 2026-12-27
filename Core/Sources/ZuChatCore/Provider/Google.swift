import Foundation

/// Gemini's generateContent API, with a key for Google AI Studio or Vertex AI
extension Client {
    private func googleURL(_ path: String, _ query: String = "") -> String {
        guard provider.vertex else { return "\(provider.baseURL)/\(path)\(query.isEmpty ? "" : "?\(query)")" }
        let key = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "https://aiplatform.googleapis.com/v1/publishers/google/\(path)?key=\(key)\(query.isEmpty ? "" : "&\(query)")"
    }

    func google(
        _ messages: [Message], _ parameters: Parameters, _ update: (Reply) async -> Void
    ) async throws -> Reply {
        let shows = parameters.streams
        let request = HTTPRequest(
            googleURL("models/\(parameters.model.slug):streamGenerateContent", "alt=sse"),
            headers: headers(session: parameters.sessionID),
            body: googleBody(messages, parameters)
        )
        var decoder = GoogleDecoder()
        let reply = try await stream(request, { if shows { await update($0) } }) { try decoder.accept($0, &$1) }
        if !shows { await update(reply) }
        return reply
    }

    func googleBody(_ messages: [Message], _ p: Parameters) -> JSON {
        let model = p.model
        let makesImages = model.output.contains(.image)
        var config: [String: JSON] = [:]
        config["temperature"] = p.temperature.map(JSON.double)
        config["topP"] = p.topP.map(JSON.double)
        config["maxOutputTokens"] = p.maxTokens.map(JSON.int)
        if makesImages { config["responseModalities"] = ["TEXT", "IMAGE"] }
        if model.can(.reasoning) { config["thinkingConfig"] = thinking(p.reasoning, model) }

        var body: [String: JSON] = [
            "generationConfig": .object(config),
            "contents": .array(messages.filter { $0.role != .system && $0.isSendable }.flatMap(googleTurns)),
            "safetySettings": .array(["HARASSMENT", "HATE_SPEECH", "SEXUALLY_EXPLICIT", "DANGEROUS_CONTENT", "CIVIC_INTEGRITY"]
                .map { ["category": .string("HARM_CATEGORY_\($0)"), "threshold": "OFF"] }),
        ]
        if !makesImages, let system = messages.first(where: { $0.role == .system }) {
            body["systemInstruction"] = ["parts": [["text": .string(system.text)]]]
        }
        var tools: [JSON] = []
        if !p.usableTools.isEmpty {
            tools.append(["functionDeclarations": .array(p.usableTools.map {
                ["name": .string($0.name), "description": .string($0.description), "parameters": Self.supported($0.schema)]
            })])
        }
        let builtIn = model.tools.filter { $0 != .imageGeneration }
        tools += builtIn.map { $0 == .search ? ["googleSearch": [:]] : ["urlContext": [:]] }
        if !tools.isEmpty { body["tools"] = .array(tools) }
        if !p.usableTools.isEmpty, !builtIn.isEmpty { body["toolConfig"] = ["includeServerSideToolInvocations": true] }
        return .object(body)
    }

    private func thinking(_ level: ReasoningLevel, _ model: Model) -> JSON {
        var config: [String: JSON] = ["includeThoughts": true]
        let slug = model.baseSlug
        if slug.contains("gemini-3") || slug.contains("gemini-4") {
            switch level {
            case .auto: break
            case .off: config["thinkingLevel"] = "minimal"
            case .xhigh, .max: config["thinkingLevel"] = "xhigh"
            default: config["thinkingLevel"] = .string(level.rawValue)
            }
        } else if level == .off {
            // 2.5 Pro cannot stop thinking
            if !slug.contains("2.5-pro") { config = ["includeThoughts": false, "thinkingBudget": 0] }
        } else if level != .auto {
            config["thinkingBudget"] = .int(level.budget)
        }
        return .object(config)
    }

    /// Without the schema keywords Gemini refuses
    private static func supported(_ schema: JSON) -> JSON {
        let refused: Set = [
            "const", "exclusiveMaximum", "exclusiveMinimum", "format", "additionalProperties", "propertyNames", "enum",
        ]
        switch schema {
        case .object(let o): return .object(o.filter { !refused.contains($0.key) }.mapValues(supported))
        case .array(let a): return .array(a.map(supported))
        default: return schema
        }
    }

    private func googleTurns(_ message: Message) -> [JSON] {
        guard message.role == .assistant else {
            return [["role": "user", "parts": .array(message.parts.compactMap(googlePart))]]
        }
        var turns: [JSON] = []
        var waiting: [JSON] = []
        for group in PartGroup.split(message.parts) {
            switch group {
            case .content(let parts): waiting += parts.flatMap(googleParts)
            case .tools(let parts):
                for part in parts {
                    guard let tool = part.tool else { continue }
                    var call: JSON = ["functionCall": [
                        "name": .string(tool.name), "args": tool.arguments, "id": .string(tool.id),
                    ]]
                    if let signature = part.metadata?["thoughtSignature"] { call.set("thoughtSignature", signature) }
                    waiting.append(call)
                }
                turns.append(["role": "model", "parts": .array(waiting)])
                waiting = []
                turns.append(["role": "user", "parts": .array(parts.compactMap(\.tool).map(googleResult))])
            }
        }
        if !waiting.isEmpty { turns.append(["role": "model", "parts": .array(waiting)]) }
        return turns
    }

    private func googleParts(_ part: Part) -> [JSON] {
        guard part.serverTool != nil else { return googlePart(part).map { [$0] } ?? [] }
        guard let meta = part.metadata, meta["server_tool_protocol"]?.string == "google_generate_content" else { return [] }
        return [meta["server_tool_call"], meta["server_tool_result"]].compactMap { $0 }
    }

    private func googlePart(_ part: Part) -> JSON? {
        var result: JSON
        switch part.kind {
        case .text(let text): result = ["text": .string(text)]
        case .reasoning(let r): result = ["text": .string(r.text), "thought": true]
        case .image(let url), .video(let url), .audio(let url):
            guard let m = media(url) else { return nil }
            result = ["inlineData": ["mimeType": .string(m.mime), "data": .string(m.base64)]]
        default: return nil
        }
        if let signature = part.metadata?["thoughtSignature"] { result.set("thoughtSignature", signature) }
        return result
    }

    private func googleResult(_ tool: ToolCall) -> JSON {
        var response: [String: JSON] = [:]
        let files = tool.output.filter { $0.text == nil }.compactMap(googlePart)
        if tool.output.contains(where: { $0.text != nil }) { response["result"] = .string(tool.outputText) }
        else if files.isEmpty { response["result"] = " " }
        var result: JSON = ["name": .string(tool.name), "id": .string(tool.id)]
        if !files.isEmpty {
            result.set("parts", .array(files.enumerated().map { index, file in
                let name = "media_ref_\(index)"
                response[name] = ["$ref": .string(name)]
                var data = file["inlineData"]
                data.set("displayName", .string(name))
                return ["inlineData": data]
            }))
        }
        result.set("response", .object(response))
        return ["functionResponse": result]
    }

    func googleModels() async throws -> [Model] {
        let json = try await transport.json(HTTPRequest(googleURL("models", "pageSize=1000"), headers: headers()))
        return (json["models"].array ?? []).compactMap { item in
            let methods = (item["supportedGenerationMethods"].array ?? []).compactMap(\.string)
            let chats = methods.contains("generateContent")
            guard chats || methods.contains("embedContent"),
                  let slug = item["name"].string?.split(separator: "/").last else { return nil }
            var model = Model(slug: String(slug), name: item["displayName"].string?.nonBlank)
            if !chats { model.type = .embedding }
            if let context = item["inputTokenLimit"].int { model.contextLength = context }
            return model
        }
    }
}

struct GoogleDecoder {
    private var toolCount = 0
    private let session = newID().prefix(8)

    mutating func accept(_ event: ServerEvent, _ reply: inout Reply) throws -> Bool {
        if event.data == "[DONE]" { return true }
        let json = try JSON(parsing: event.data)
        if !json["error"].isNull { throw APIError(json: json["error"]) }
        if let reason = json["promptFeedback"]["blockReason"].string { throw APIError("Prompt blocked: \(reason)") }
        let usage = json["usageMetadata"]
        if usage.object != nil {
            reply.update(Usage(
                prompt: usage["promptTokenCount"].int ?? 0,
                completion: (usage["candidatesTokenCount"].int ?? 0) + (usage["thoughtsTokenCount"].int ?? 0),
                cached: usage["cachedContentTokenCount"].int ?? 0
            ))
        }
        let candidate = json["candidates"][0]
        if let reason = candidate["finishReason"].string { reply.finishReason = reason }
        for (index, part) in (candidate["content"]["parts"].array ?? []).enumerated() { add(part, index, &reply) }
        reply.cite((candidate["groundingMetadata"]["groundingChunks"].array ?? []).compactMap {
            guard let url = $0["web"]["uri"].string else { return nil }
            return Citation(title: $0["web"]["title"].string ?? url, url: url)
        })
        return false
    }

    private mutating func id() -> String {
        toolCount += 1
        return "\(session):tool-\(toolCount)"
    }

    private mutating func add(_ part: JSON, _ index: Int, _ reply: inout Reply) {
        let signature = part["thoughtSignature"].string.map { ["thoughtSignature": JSON.string($0)] }
        if let data = part["inlineData"]["data"].string {
            guard part["thought"].bool != true else { return }
            let mime = part["inlineData"]["mimeType"].string ?? "image/png"
            reply.setImage("data:\(mime);base64,\(data)", metadata: signature)
        } else if part["functionCall"].object != nil {
            let call = part["functionCall"]
            reply.addTool(call["id"].string?.nonBlank ?? id(), name: call["name"].string ?? "",
                          input: call["args"].isNull ? "" : call["args"].text, metadata: signature)
        } else if part["toolCall"].object != nil {
            let call = part["toolCall"]
            reply.updateServerTool(call["id"].string ?? id(), name: call["toolType"].string, input: call["args"], metadata: [
                "server_tool_protocol": "google_generate_content", "server_tool_call": part, "server_tool_call_index": .int(index),
            ])
        } else if part["toolResponse"].object != nil {
            let result = part["toolResponse"]
            reply.updateServerTool(
                result["id"].string ?? id(), name: result["toolType"].string, output: result["response"], status: "completed",
                metadata: ["server_tool_protocol": "google_generate_content", "server_tool_result": part,
                           "server_tool_result_index": .int(index)]
            )
        } else {
            let text = part["text"].string ?? ""
            if part["thought"].bool == true {
                reply.addReasoning(text, metadata: signature)
            } else if !text.isEmpty {
                reply.addText(text, metadata: signature)
            } else if let signature {
                // A signature on its own belongs to the part before it
                if let last = reply.parts.indices.last, reply.parts[last].metadata == nil, reply.parts[last].tool == nil {
                    reply.parts[last].metadata = signature
                } else {
                    reply.parts.append(Part(.text(""), metadata: signature))
                }
            }
        }
    }
}
