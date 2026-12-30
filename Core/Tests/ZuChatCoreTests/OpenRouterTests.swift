import Foundation
import Testing
@testable import ZuChatCore

struct OpenRouterTests {
    private func client(_ transport: FakeTransport) -> Client { Client("key", transport: transport) }

    @Test func streams() async throws {
        let transport = FakeTransport([.lines([
            #"data: {"choices":[{"delta":{"reasoning":"Hmm","reasoning_details":[{"type":"reasoning.text","text":"Hmm","index":0}]}}]}"#, "",
            ": OPENROUTER PROCESSING", "",
            chunk("Hel"), "", chunk("lo"), "",
            #"data: {"choices":[{"delta":{"annotations":[{"type":"url_citation","url_citation":{"url":"https://a.b","title":"A"}}]},"finish_reason":"stop"}],"usage":{"prompt_tokens":9,"completion_tokens":3}}"#, "",
            "data: [DONE]", "",
        ])])
        let parameters = Parameters(model: testModel(), reasoning: .high)
        var updates = 0
        let reply = try await client(transport).reply(to: [.system("Be kind"), .user("Hi")], parameters) { _ in updates += 1 }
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
        _ = try await client(transport).reply(to: [.user("1+1"), message, .user("Thanks")], Parameters(model: testModel()))
        let sent = transport.requests[0].body?["messages"].array ?? []
        #expect(sent.map { $0["role"].string } == ["user", "assistant", "tool", "assistant", "user"])
        #expect(sent[1]["tool_calls"][0]["function"]["name"].string == "add")
        #expect(sent[2]["tool_call_id"].string == "c1")
        #expect(sent[2]["content"].string == "2")
    }

    @Test func errorsCarryTheProvidersMessage() async throws {
        let transport = FakeTransport([.status(402, ["error": ["message": "Out of credit", "code": 402]], [:])])
        await #expect(performing: {
            _ = try await self.client(transport).reply(to: [.user("Hi")], Parameters(model: testModel()))
        }, throws: { error in
            let error = error as? APIError
            return error?.status == 402 && error?.message.contains("Out of credit") == true
        })
    }

    @Test func listOfModels() throws {
        let data = js(["data": [
            entry("maker/thing-2", "Maker: Thing 2", context: 64000),
            entry("maker/thing-2:batch", "Maker: Thing 2 (batch)", endpoints: ["/api/v1/batches"]),
            entry("maker/painter", "Maker: Painter", output: ["image"]),
            ["name": "Without an id"],
        ]]).data
        let list = try ModelList(data, checked: .now)
        // Batches and models that write no text are kept, but nobody sees them
        #expect(list.models.map(\.slug) == ["maker/thing-2"])
        #expect(list.model("maker/thing-2:batch") == nil && list.model("maker/painter") == nil)
        #expect(list.price(of: "maker/thing-2:batch") != nil)
        let model = try #require(list.model("maker/thing-2"))
        #expect(model.title == "Thing 2" && model.name == "Maker: Thing 2" && model.contextLength == 64000)
        #expect(model.input == [.text, .image] && model.output == [.text])
        #expect(model.can(.tool) && model.can(.reasoning) && model.canChat && !model.isBatch)
        #expect(list.model("maker/thing-2:nitro")?.contextLength == 64000)
        #expect(throws: (any Error).self) { try ModelList(Data("<html>".utf8), checked: .now) }
    }

    /// Settings of older versions and of Android have several providers and models with ids of their own
    @Test func onlyOpenRouterStays() throws {
        let raw: JSON = [
            "providers": [
                ["id": "1eeea727-9ee5-4cae-93e6-6fb01a4d051e", "type": "openai", "name": "OpenAI", "apiKey": "other-key", "models": [["id": "uuid-1", "modelId": "gpt-5", "displayName": "GPT-5"]]],
                ["id": .string(OpenRouter.id), "type": "openai", "name": "OpenRouter", "baseUrl": "https://openrouter.ai/api/v1", "models": [["id": "uuid-2", "modelId": "maker/thing-2", "displayName": "My thing"]]],
                ["id": "mine", "type": "openai", "name": "Second", "baseUrl": "https://openrouter.ai/api/v1/", "apiKey": "right-key", "models": [["id": "uuid-3", "modelId": "maker/old-1", "displayName": "Maker: Old 1"]]],
            ],
            "assistants": [["id": "a", "name": "A", "chatModelId": "uuid-1"], ["id": "b", "name": "B", "chatModelId": "uuid-3"]],
            "chatModelId": "uuid-2", "fastModelId": "uuid-1", "memoryModelId": "uuid-1", "favoriteModels": ["uuid-1", "uuid-2", "uuid-3"],
        ]
        let settings = Settings(raw: raw).normalized()
        #expect(settings.apiKey == "right-key")
        #expect(settings.raw["providers"].array?.count == 1 && !settings.raw.text.contains("other-key"))
        #expect(settings.assistants.map(\.modelID) == [nil, "uuid-3"])
        #expect(settings.fastModelID.isEmpty && settings.memoryModelID == nil && settings.favourites == ["uuid-2", "uuid-3"])
        #expect(settings.normalized() == settings)

        let list = try ModelList(js(["data": [entry("maker/thing-2", "Maker: Thing 2")]]).data, checked: .now)
        let known = try #require(settings.model("uuid-2", in: list))
        #expect(known.id == "uuid-2" && known.title == "Thing 2" && known.contextLength == 200_000 && !known.isGone)
        // Without a list nothing is called gone
        #expect(settings.model("uuid-3", in: .empty)?.isGone == false)
        let gone = try #require(settings.model("uuid-3", in: list))
        #expect(gone.isGone && gone.title == "Old 1")
        #expect(settings.model("maker/other-3", in: list)?.isGone == true && settings.model("uuid-1", in: list) == nil)
        // A chat that used another provider goes on with the default
        var chat = Chat(assistantID: "a")
        chat.config = ChatConfig()
        chat.config?.modelID = "uuid-1"
        #expect(settings.model(of: chat, in: list)?.id == "uuid-2")
    }

    /// The entry of OpenRouter could be pointed at another service. Its key must not go to OpenRouter then.
    @Test func keysOfOthersStayAway() {
        let raw: JSON = ["providers": [["id": .string(OpenRouter.id), "baseUrl": "https://api.example.com/v1", "apiKey": "other-key"]]]
        #expect(Settings(raw: raw).normalized().apiKey.isEmpty)
    }

    @Test func keyAndBalance() async throws {
        let transport = FakeTransport([
            .json(["data": ["label": "x", "limit_remaining": .null]]), .status(401, ["error": ["message": "User not found.", "code": 401]], [:]), .json(["data": ["limit_remaining": 0]]),
            .json(["data": ["total_credits": 20, "total_usage": 7.5]]),
        ])
        try await client(transport).checkKey()
        await #expect(throws: APIError.self) { try await client(transport).checkKey() }
        await #expect(throws: APIError("The limit of this key is used up")) { try await client(transport).checkKey() }
        #expect(try await client(transport).balance() == 12.5)
        #expect(transport.requests.map(\.url) == Array(repeating: "https://openrouter.ai/api/v1/key", count: 3) + ["https://openrouter.ai/api/v1/credits"])
        #expect(transport.requests[0].headers["Authorization"] == "Bearer key")
    }

    @Test func whatOfflineMeans() {
        func offline(_ endpoints: JSON) -> Bool { Uptime.saysOffline(["data": ["endpoints": endpoints]]) }
        #expect(offline([["uptime_last_5m": 0], ["uptime_last_5m": 0]]))
        #expect(offline([["uptime_last_5m": 0], ["uptime_last_5m": .null, "uptime_last_30m": 0]]))
        #expect(!offline([["uptime_last_5m": 0], ["uptime_last_5m": 3.5]]))
        // The status is about something else, and a missing number says nothing
        #expect(!offline([["status": -2, "uptime_last_5m": 99]]))
        #expect(!offline([["uptime_last_5m": 0], ["uptime_last_1d": 0]]))
        #expect(!offline([]))
        #expect(!Uptime.saysOffline(["error": ["message": "Not Found"]]))
    }
}

@MainActor struct ModelListTests {
    private let list: JSON = ["data": [entry("new/model-1", "New: Model 1")]]

    @Test func updates() async throws {
        let transport = FakeTransport([])
        let engine = try await testEngine(transport)
        #expect(engine.models.models.count == 2 && transport.requests.isEmpty)
        // Nothing useful came back
        transport.add(.failure(URLError(.notConnectedToInternet)), .json(["data": []]), .status(500, [:], [:]))
        for _ in 0..<3 { await #expect(throws: (any Error).self) { try await engine.checkModels(now: true) } }
        #expect(engine.models.models.count == 2 && !engine.isCheckingModels)
        transport.add(.json(list))
        try await engine.checkModels(now: true)
        #expect(engine.models.models.map(\.title) == ["Model 1"])
        #expect(engine.model("test/model")?.isGone == true)
        #expect(transport.requests.last?.headers.isEmpty == true)
        // Kept for the next start, and not in the settings
        let again = try Engine(store: engine.store, transport: FakeTransport([]))
        try await again.checkModels()
        #expect(again.models.models.map(\.slug) == ["new/model-1"])
        #expect(!engine.settings.raw.text.contains("new/model-1"))
    }

    @Test func offlineModels() async throws {
        let offline: JSON = ["data": ["endpoints": [["uptime_last_5m": 0]]]], online: JSON = ["data": ["endpoints": [["uptime_last_5m": 98]]]]
        let transport = FakeTransport([.json(offline)])
        let engine = try await testEngine(transport)
        let model = try #require(engine.model("test/model"))
        #expect(!engine.uptime.wasOffline(model))
        #expect(await engine.uptime.ask(model))
        #expect(engine.uptime.wasOffline(model) && engine.uptime.isOffline(model))
        #expect(transport.requests[0].url == "https://openrouter.ai/api/v1/models/test/model/endpoints")
        // The answer counts for a while
        engine.uptime.appeared(model)
        #expect(transport.requests.count == 1)
        // Without an answer it can be used
        #expect(await engine.uptime.ask(model) == false)
        #expect(!engine.uptime.isOffline(model))
        transport.add(.json(online))
        #expect(await engine.uptime.ask(model) == false)
    }

    /// After a failed request the model is asked for too, but not when the key is to blame
    @Test func failuresOfOfflineModels() async throws {
        let transport = FakeTransport([.status(502, ["error": ["message": "Provider returned error"]], [:]), .json(["data": ["endpoints": [["uptime_last_5m": 0]]]])])
        let engine = try await testEngine(transport)
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        #expect(engine.failures.map(\.title) == ["Test Model Is Offline"] && engine.failures.first?.isOffline == true)
        engine.dismiss(engine.failures[0])
        transport.add(.status(500, ["error": ["message": "Broken"]], [:]), .json(["data": ["endpoints": [["uptime_last_5m": 80]]]]))
        engine.regenerate(session.chat.messages[0].id, in: session)
        await finish(session)
        #expect(engine.failures.map(\.isOffline) == [false] && engine.failures.first?.message.contains("Broken") == true)
    }

    @Test func withoutAKey() async throws {
        let transport = FakeTransport([])
        var settings = testSettings()
        settings.apiKey = " "
        let engine = try await testEngine(transport, settings)
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        #expect(engine.failures.first?.message.contains("key") == true)
    }
}
