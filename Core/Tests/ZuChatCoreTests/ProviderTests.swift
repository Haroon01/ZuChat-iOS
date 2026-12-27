import Foundation
import Testing
@testable import ZuChatCore

struct ProviderTests {
    private func client(_ kind: String, _ transport: FakeTransport, _ change: (inout Provider) -> Void = { _ in }) -> Client {
        var provider = Settings().providers[0]
        provider.raw.set("type", .string(kind))
        provider.baseURL = "https://api.example.com/v1"
        provider.apiKey = "key"
        change(&provider)
        return Client(provider, transport: transport)
    }

    @Test func openRouterIsFirstAndStreams() async throws {
        let provider = Settings().providers[0]
        #expect(provider.host == "openrouter.ai")
        let transport = FakeTransport([.lines([
            #"data: {"choices":[{"delta":{"reasoning":"Hmm","reasoning_details":[{"type":"reasoning.text","text":"Hmm","index":0}]}}]}"#, "",
            ": OPENROUTER PROCESSING", "",
            chunk("Hel"), "", chunk("lo"), "",
            #"data: {"choices":[{"delta":{"annotations":[{"type":"url_citation","url_citation":{"url":"https://a.b","title":"A"}}]},"finish_reason":"stop"}],"usage":{"prompt_tokens":9,"completion_tokens":3}}"#, "",
            "data: [DONE]", "",
        ])])
        var p = provider
        p.apiKey = "key"
        let parameters = Parameters(model: testModel(), reasoning: .high)
        var updates = 0
        let reply = try await Client(p, transport: transport).reply(to: [.system("Be kind"), .user("Hi")], parameters) { _ in updates += 1 }
        #expect(reply.text == "Hello")
        #expect(reply.parts.first?.reasoning?.text == "Hmm")
        #expect(reply.parts.first?.reasoning?.finishedAt != nil)
        #expect(reply.citations == [Citation(title: "A", url: "https://a.b")])
        #expect(reply.usage == Usage(prompt: 9, completion: 3))
        #expect(updates > 2)
        let request = transport.requests[0]
        #expect(request.url == "https://openrouter.ai/api/v1/chat/completions")
        #expect(request.headers["Authorization"] == "Bearer key")
        #expect(request.body?["messages"][0]["role"].string == "system")
        #expect(request.body?["reasoning"]["effort"].string == "high")
        #expect(request.body?["stream"].bool == true)
    }

    @Test func toolCallsAndResultsAreSentBack() async throws {
        var tool = ToolCall(id: "c1", name: "add", input: #"{"a":1}"#, output: [.text("2")])
        tool.finishedAt = .now
        let message = Message(role: .assistant, parts: [.text("Let me see"), Part(.tool(tool)), .text("It is 2")])
        let transport = FakeTransport([say("ok")])
        _ = try await client("openai", transport).reply(to: [.user("1+1"), message, .user("Thanks")], Parameters(model: testModel()))
        let sent = transport.requests[0].body?["messages"].array ?? []
        #expect(sent.map { $0["role"].string } == ["user", "assistant", "tool", "assistant", "user"])
        #expect(sent[1]["tool_calls"][0]["function"]["name"].string == "add")
        #expect(sent[2]["tool_call_id"].string == "c1")
        #expect(sent[2]["content"].string == "2")
    }

    @Test func errorsCarryTheProvidersMessage() async throws {
        let transport = FakeTransport([.status(402, ["error": ["message": "Out of credit", "code": 402]], [:])])
        await #expect(performing: {
            _ = try await self.client("openai", transport).reply(to: [.user("Hi")], Parameters(model: testModel()))
        }, throws: { error in
            let error = error as? APIError
            return error?.status == 402 && error?.message.contains("Out of credit") == true
        })
    }

    @Test func responsesStream() async throws {
        let transport = FakeTransport([events([
            ["type": "response.output_item.added", "output_index": 0, "item": ["type": "reasoning", "id": "r1", "encrypted_content": ""]],
            ["type": "response.reasoning_summary_text.delta", "item_id": "r1", "summary_index": 0, "delta": "Thinking"],
            ["type": "response.output_item.done", "output_index": 0, "item": [
                "type": "reasoning", "id": "r1", "encrypted_content": "SECRET", "summary": [["type": "summary_text", "text": "Thinking"]],
            ]],
            ["type": "response.output_text.delta", "item_id": "m1", "content_index": 0, "delta": "Hi "],
            ["type": "response.output_text.delta", "item_id": "m1", "content_index": 0, "delta": "there"],
            ["type": "response.output_item.added", "output_index": 2, "item": ["type": "function_call", "id": "f1", "call_id": "c1", "name": "look"]],
            ["type": "response.function_call_arguments.delta", "item_id": "f1", "output_index": 2, "delta": "{\"q\""],
            ["type": "response.function_call_arguments.delta", "item_id": "f1", "output_index": 2, "delta": ":1}"],
            ["type": "response.function_call_arguments.done", "item_id": "f1", "output_index": 2, "arguments": "{\"q\":1}"],
            ["type": "response.completed", "response": ["status": "completed", "usage": [
                "input_tokens": 12, "output_tokens": 6, "input_tokens_details": ["cached_tokens": 8],
            ]]],
        ])])
        let c = client("openai", transport) { $0.usesResponses = true }
        let reply = try await c.reply(to: [.system("S"), .user("Hi")], Parameters(model: testModel(), reasoning: .low))
        #expect(reply.text == "Hi there")
        let thought = try #require(reply.parts.first)
        #expect(thought.reasoning?.text == "Thinking")
        #expect(thought.reasoning?.isSummary == true)
        #expect(thought.metadata?["encrypted_content"]?.string == "SECRET")
        #expect(reply.tools.map(\.input) == [#"{"q":1}"#])
        #expect(reply.usage == Usage(prompt: 12, completion: 6, cached: 8))
        let body = try #require(transport.requests[0].body)
        #expect(body["instructions"].string == "S")
        #expect(body["reasoning"]["effort"].string == "low")

        // The next request must send the thinking back
        var tool = reply.tools[0]
        tool.output = [.text("found")]
        var parts = reply.parts
        parts[2].kind = .tool(tool)
        transport.add(events([["type": "response.completed", "response": ["status": "completed"]]]))
        _ = try? await c.reply(to: [.user("Hi"), Message(role: .assistant, parts: parts)], Parameters(model: testModel()))
        let input = transport.requests[1].body?["input"].array ?? []
        #expect(input.map { $0["type"].string ?? $0["role"].string } == ["user", "reasoning", "assistant", "function_call", "function_call_output"])
        #expect(input[1]["encrypted_content"].string == "SECRET")
    }

    @Test func claudeStreamWithPause() async throws {
        let transport = FakeTransport([
            events([
                ["type": "message_start", "message": ["usage": ["input_tokens": 5, "cache_read_input_tokens": 10, "output_tokens": 1]]],
                ["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": "", "signature": ""]],
                ["type": "content_block_delta", "index": 0, "delta": ["type": "thinking_delta", "thinking": "Mm"]],
                ["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "sig"]],
                ["type": "content_block_stop", "index": 0],
                ["type": "content_block_start", "index": 1, "content_block": ["type": "server_tool_use", "id": "s1", "name": "web_search", "input": [:]]],
                ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": "{\"query\":\"x\"}"]],
                ["type": "content_block_stop", "index": 1],
                ["type": "message_delta", "delta": ["stop_reason": "pause_turn"], "usage": ["output_tokens": 4]],
                ["type": "message_stop"],
            ]),
            events([
                ["type": "message_start", "message": ["usage": ["input_tokens": 20, "output_tokens": 1]]],
                ["type": "content_block_start", "index": 0, "content_block": ["type": "web_search_tool_result", "tool_use_id": "s1", "content": []]],
                ["type": "content_block_stop", "index": 0],
                ["type": "content_block_start", "index": 1, "content_block": ["type": "text", "text": ""]],
                ["type": "content_block_delta", "index": 1, "delta": ["type": "text_delta", "text": "Done"]],
                ["type": "content_block_stop", "index": 1],
                ["type": "message_delta", "delta": ["stop_reason": "end_turn"], "usage": ["output_tokens": 3]],
                ["type": "message_stop"],
            ]),
        ])
        let c = client("claude", transport) { $0.promptCaching = true }
        let history: [Message] = [.system("S"), .user("One"), .assistant("Two"), .user("Three")]
        let reply = try await c.reply(to: history, Parameters(model: testModel("claude-opus-5-6"), reasoning: .high))
        #expect(reply.text == "Done")
        #expect(reply.parts[0].metadata?["signature"]?.string == "sig")
        let search = try #require(reply.parts.compactMap(\.serverTool).first)
        #expect(search.status == "completed")
        #expect(search.input["query"].string == "x")
        #expect(reply.usage == Usage(prompt: 35, completion: 7, cached: 10))
        #expect(transport.requests.count == 2)
        let body = try #require(transport.requests[0].body)
        #expect(body["thinking"]["type"].string == "adaptive")
        #expect(body["output_config"]["effort"].string == "high")
        #expect(body["messages"][0]["content"][0]["cache_control"]["type"].string == "ephemeral")
        #expect(body["messages"][2]["content"][0]["cache_control"].isNull)
        #expect(transport.requests[0].headers["x-api-key"] == "key")
        #expect(transport.requests[1].body?["messages"][3]["content"][0]["signature"].string == "sig")
    }

    @Test func googleStream() async throws {
        let transport = FakeTransport([.lines([
            #"data: {"candidates":[{"content":{"parts":[{"text":"Hmm","thought":true}]}}]}"#, "",
            #"data: {"candidates":[{"content":{"parts":[{"text":"Yes"}]}}]}"#, "",
            #"data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"f","args":{"a":1}},"thoughtSignature":"T"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":7,"candidatesTokenCount":2,"thoughtsTokenCount":3}}"#, "",
        ])])
        let tool = Tool(name: "f", description: "d", schema: .input(["a": .field("string", "x", options: ["1"])])) { _ in [] }
        let c = client("google", transport) { $0.baseURL = "https://g.example/v1beta" }
        let reply = try await c.reply(to: [.system("S"), .user("Hi")], Parameters(model: testModel("gemini-3-pro"), reasoning: .max, tools: [tool]))
        #expect(reply.text == "Yes")
        #expect(reply.parts[0].reasoning?.text == "Hmm")
        #expect(reply.tools[0].arguments["a"].int == 1)
        #expect(reply.parts.last?.metadata?["thoughtSignature"]?.string == "T")
        #expect(reply.usage == Usage(prompt: 7, completion: 5))
        let request = transport.requests[0]
        #expect(request.url == "https://g.example/v1beta/models/gemini-3-pro:streamGenerateContent?alt=sse")
        #expect(request.body?["generationConfig"]["thinkingConfig"]["thinkingLevel"].string == "xhigh")
        #expect(request.body?["tools"][0]["functionDeclarations"][0]["parameters"]["properties"]["a"]["enum"].isNull == true)
        #expect(request.body?["systemInstruction"]["parts"][0]["text"].string == "S")
    }

    @Test func openRouterModelsDescribeThemselves() async throws {
        let transport = FakeTransport([.json(["data": [[
            "id": "maker/thing", "name": "Thing", "context_length": 64000,
            "architecture": ["input_modalities": ["text", "image"], "output_modalities": ["text"]],
            "supported_parameters": ["tools", "reasoning"],
        ]]])])
        let model = try #require(try await Client(Settings().providers[0], transport: transport).models().first)
        #expect(model.name == "Thing")
        #expect(model.input == [.text, .image])
        #expect(model.can(.tool) && model.can(.reasoning))
        #expect(model.contextLength == 64000)
    }

    @Test func catalogueKnowsCommonModels() {
        let model = ModelCatalogue.shared.describe(Model(slug: "anthropic/claude-sonnet-4.5:beta"))
        #expect(model.can(.tool) && model.can(.reasoning))
        #expect(model.input.contains(.image))
        #expect(model.contextLength >= 200_000)
    }

    @Test func balances() async throws {
        let json: JSON = ["data": ["total": 10.5, "used": 4.25], "list": [["left": "3"]]]
        #expect(try ResultExpression.evaluate("data.total - data.used", on: json) == "6.25")
        #expect(try ResultExpression.evaluate("list[0].left", on: json) == "3")
        #expect(try ResultExpression.evaluate("(data.total + 1.5) / 2", on: json) == "6")
        #expect(throws: APIError.self) { try ResultExpression.evaluate("data.missing", on: json) }
        let provider = Settings().providers[0]
        let transport = FakeTransport([.json(["data": ["total_credits": 20, "total_usage": 7.5]])])
        var enabled = provider
        enabled.quota.enabled = true
        enabled.apiKey = "k"
        #expect(try await Client(enabled, transport: transport).balance() == "12.50")
        #expect(transport.requests[0].headers["Authorization"] == "Bearer k")
    }
}
