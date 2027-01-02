import Foundation
import Testing
@testable import ZuChatCore

@MainActor struct CachingTests {
    private static let claude = "anthropic/claude-sonnet-5.6", qwen = "qwen/qwen4-max"

    /// As OpenRouter lists them: most makers that cache by themselves have no price for writing, OpenAI has one all the same
    private static let list: [JSON] = [
        entry(claude, "Claude", pricing: ["input_cache_read": "0.0000002", "input_cache_write": "0.0000025", "input_cache_write_1h": "0.000004"]),
        entry(qwen, "Qwen Max", pricing: ["input_cache_read": "0.0000001", "input_cache_write": "0.0000018"]),
        entry("qwen/qwen3-32b", "Qwen Small", pricing: ["input_cache_read": "0.0000001"]),
        entry("openai/gpt-5.6", "GPT", pricing: ["input_cache_read": "0.0000002", "input_cache_write": "0.0000025"]),
    ]

    private func settings(_ model: ID, _ caching: Caching = .short) -> Settings {
        var settings = testSettings(model)
        settings.caching = caching
        settings.assistants[0].systemPrompt = "Be kind"
        settings.assistants[0].writesOwn = true
        return settings
    }

    /// Where the markers are: the numbers of the messages, and "end" for the one that OpenRouter places itself
    private func marks(_ request: HTTPRequest) -> [String] {
        let body = request.body ?? .null
        let marked = (body["messages"].array ?? []).enumerated().filter { _, message in message["content"].array?.contains { !$0["cache_control"].isNull } == true }
        return marked.map { String($0.offset) } + (body["cache_control"].isNull ? [] : ["end"])
    }

    /// Every life in a request
    private func lives(_ request: HTTPRequest) -> Set<String> {
        let body = request.body ?? .null
        let all = [body["cache_control"]] + (body["messages"].array ?? []).flatMap { $0["content"].array ?? [] }.map { $0["cache_control"] }
        return Set(all.filter { !$0.isNull }.map { "\($0["type"].string ?? "?") \($0["ttl"].string ?? "-")" })
    }

    private func talk(_ model: ID, _ caching: Caching = .short, turns: Int = 2, change: (inout Settings) -> Void = { _ in }) async throws -> [HTTPRequest] {
        var settings = settings(model, caching)
        change(&settings)
        let transport = FakeTransport((0..<turns).map { say("Reply \($0)") })
        let engine = try await testEngine(transport, settings, models: Self.list)
        let session = engine.newChat()
        for turn in 0..<turns {
            engine.send([.text("Question \(turn)")], in: session)
            await finish(session)
        }
        return transport.requests
    }

    @Test func claudeGetsMarkers() async throws {
        let requests = try await talk(Self.claude, turns: 3)
        // The instructions, for other chats. The end of the last request, where the cache of it ends. And the end of this one.
        #expect(requests.map(marks) == [["0", "end"], ["0", "1", "end"], ["0", "3", "end"]])
        #expect(requests.allSatisfy { lives($0) == ["ephemeral -"] })
        let messages = requests[2].body?["messages"].array ?? []
        #expect(messages[0]["content"][0]["text"].string == "Be kind" && messages[0]["content"].array?.count == 1)
        #expect(messages[3]["content"][0]["text"].string == "Question 1")
        #expect(messages.last?["content"].string == "Question 2")
    }

    @Test func qwenGetsThemWhereItNeedsThem() async throws {
        // OpenRouter places none for it
        #expect(try await talk(Self.qwen, turns: 3).map(marks) == [["0", "1"], ["0", "1", "3"], ["0", "3", "5"]])
        // These cache by themselves or not at all
        #expect(try await talk("qwen/qwen3-32b").map(marks) == [[], []])
        #expect(try await talk("openai/gpt-5.6").map(marks) == [[], []])
    }

    @Test func anHour() async throws {
        #expect(try await talk(Self.claude, .long).allSatisfy { lives($0) == ["ephemeral 1h"] })
        // It only knows five minutes
        #expect(try await talk(Self.qwen, .long).allSatisfy { lives($0) == ["ephemeral -"] })
    }

    @Test func off() async throws {
        #expect(try await talk(Self.claude, .off).map(marks) == [[], []])
        let plain = try await talk(Self.claude, .off)[1].body?["messages"].array?.map { $0["content"].string }
        #expect(plain == ["Be kind", "Question 0", "Reply 0", "Question 1"])
    }

    @Test func assistantsCanHaveTheirOwn() async throws {
        #expect(try await talk(Self.claude, .short) { $0.assistants[0].caching = .off }.map(marks) == [[], []])
        #expect(try await talk(Self.claude, .off) { $0.assistants[0].caching = .long }.allSatisfy { lives($0) == ["ephemeral 1h"] })
    }

    @Test func settingsAreKept() throws {
        var settings = Settings()
        #expect(settings.caching == .short && settings.assistants.allSatisfy { $0.caching == nil })
        #expect(settings.caching(of: settings.assistants[0]) == .short)
        settings.caching = .long
        settings.assistants[0].caching = .off
        let store = try Store(temporaryFolder())
        try store.save(settings)
        let loaded = try store.loadSettings()
        #expect(loaded.caching == .long && loaded.assistants[0].caching == .off && loaded.assistants[1].caching == nil)
        #expect(loaded.caching(of: loaded.assistants[0]) == .off && loaded.caching(of: loaded.assistants[1]) == .long)
        // From a version that knows more
        #expect(Settings(raw: ["iosPromptCaching": "2d"]).caching == .short)
    }

    /// All but the markers is the same, so that the text of a request begins like the one before
    @Test func requestsBeginTheSame() async throws {
        func plain(_ request: HTTPRequest) -> [JSON] {
            (request.body?["messages"].array ?? []).map { message in
                let text = message["content"].string ?? message["content"].array?.compactMap { $0["text"].string }.joined() ?? ""
                return [message["role"], .string(text), message["tool_calls"], message["tool_call_id"]]
            }
        }
        var settings = settings(Self.claude)
        settings.assistants[0].timeReminder = true
        let transport = FakeTransport([call("get_time_info", [:]), say("Now"), say("Later")])
        let engine = try await testEngine(transport, settings, models: Self.list)
        let session = engine.newChat()
        for text in ["What time is it?", "Thanks"] {
            engine.send([.text(text)], in: session)
            await finish(session)
        }
        let sent = transport.requests.map(plain)
        #expect(sent.count == 3)
        #expect(Array(sent[1].prefix(sent[0].count)) == sent[0] && Array(sent[2].prefix(sent[1].count)) == sent[1])
        #expect(transport.requests.allSatisfy { $0.body?["tools"] == transport.requests[0].body?["tools"] })
        // The result of a tool has no marker of its own, as nobody says whether it may. The reminder and the question are one.
        #expect(transport.requests.map(marks) == [["0", "end"], ["0", "2", "end"], ["0", "2", "end"]])
    }

    @Test func picturesAndEmptyTexts() {
        let client = Client("key", transport: FakeTransport()) { _ in Media(mime: "image/png", base64: "AAAA") }
        let picture = Message(role: .user, parts: [.text("Look"), .image("a.png")]), empty = Message(role: .user, parts: [.image("b.png"), .image("c.png")])
        let parameters = Parameters(model: marked(Self.qwen), caching: .short)
        let messages = client.chatBody([picture, .assistant("A cat"), empty], parameters)["messages"]
        // Only text may have one
        #expect(!messages[0]["content"][0]["cache_control"].isNull && messages[0]["content"][1]["cache_control"].isNull)
        #expect(messages[2]["content"].array?.allSatisfy { $0["cache_control"].isNull } == true)
    }

    private func marked(_ slug: String) -> Model {
        var model = testModel(slug)
        model.price = Price(["prompt": "0.000001", "completion": "0.000002", "input_cache_write": "0.00000125"])
        return model
    }

    @Test func titlesAreNotKept() async throws {
        let transport = FakeTransport([say("Hello"), .json(["choices": [["message": ["content": "A title"]]]])])
        var settings = settings(Self.claude)
        settings.autoTitle = true
        let engine = try await testEngine(transport, settings, models: Self.list)
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        for _ in 0..<200 where transport.requests.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(transport.requests.map(marks) == [["0", "end"], []])
    }

    // MARK: Memories

    private func remembering(_ caching: Caching) async throws -> (Engine, FakeTransport, Session, ID) {
        var settings = settings(Self.claude, caching)
        settings.assistants[0].memory = true
        settings.assistants[0].autoMemory = false
        let transport = FakeTransport(), engine = try await testEngine(transport, settings, models: Self.list)
        return (engine, transport, engine.newChat(), settings.assistants[0].memoryID)
    }

    private func ask(_ engine: Engine, _ transport: FakeTransport, _ session: Session) async -> String {
        transport.add(say("Fine"))
        engine.send([.text("Hi")], in: session)
        await finish(session)
        let content = transport.requests.last?.body?["messages"][0]["content"]
        return content?.string ?? content?[0]["text"].string ?? ""
    }

    /// A memory that the model wrote would change the instructions, and the whole chat would have to be paid for again.
    /// It knows what it wrote, as that is in the chat.
    @Test func aMemoryDoesNotEndTheCache() async throws {
        let (engine, transport, session, bank) = try await remembering(.short)
        let before = await ask(engine, transport, session)
        transport.add(call("memory_write", ["path": "/profile.md", "content": "- Has a cat", "if_version": "new"]))
        #expect(await ask(engine, transport, session) == before)
        #expect(try engine.store.memories(bank).count == 1)
        #expect(await ask(engine, transport, session) == before, "The cache starts anew")
        // Another chat has it at once
        #expect(await ask(engine, transport, engine.newChat()).contains("Has a cat"))
        // And so has this one when its cache is gone
        session.cached?.at -= 301
        #expect(await ask(engine, transport, session).contains("Has a cat"))
    }

    @Test func whatTheUserChangesCountsAtOnce() async throws {
        let (engine, transport, session, bank) = try await remembering(.long)
        try engine.store.writeMemory(bank, "/profile.md", "- Has a cat")
        #expect(await ask(engine, transport, session).contains("Has a cat"))
        try engine.store.writeMemory(bank, "/profile.md", "- Has a dog")
        #expect(await ask(engine, transport, session).contains("Has a dog"))
        try engine.store.deleteMemory(bank, "/profile.md")
        #expect(await !ask(engine, transport, session).contains("Has a dog"), "It was deleted")
    }

    @Test func withoutACacheMemoriesCountAtOnce() async throws {
        let (engine, transport, session, _) = try await remembering(.off)
        _ = await ask(engine, transport, session)
        transport.add(call("memory_write", ["path": "/profile.md", "content": "- Has a cat", "if_version": "new"]))
        _ = await ask(engine, transport, session)
        #expect(await ask(engine, transport, session).contains("Has a cat"))
    }
}
