import Foundation
import Testing
@testable import ZuChatCore

@MainActor struct ChatTests {
    @Test func sendingAndSaving() async throws {
        let transport = FakeTransport([say("Hello", " you")])
        let engine = try await testEngine(transport)
        let session = engine.newChat()
        #expect(engine.chats.isEmpty)
        engine.send([.text("Hi")], in: session)
        #expect(session.isRunning)
        await finish(session)
        #expect(session.chat.messages.map(\.text) == ["Hi", "Hello you"])
        #expect(!session.isRunning)
        #expect(engine.failures.isEmpty)
        #expect(engine.chats.map(\.preview) == ["Hello you"])
        let saved = try #require(try engine.store.chat(session.id))
        #expect(saved.nodes.map(\.id) == session.chat.nodes.map(\.id))
        #expect(saved.messages[1].usage == Usage(prompt: 10, completion: 5, cached: 4))
        #expect(saved.messages[1].modelName == "Test Model")
        #expect(saved.config?.modelID == engine.settings.chatModelID)
        let usage = try engine.store.usage(.week, settings: engine.settings, models: engine.models)
        #expect(usage.total.total == 15)
        #expect(usage.points.count == 7)
        #expect(usage.models.map(\.name) == ["Test Model"])
    }

    @Test func removedChatsCanComeBack() async throws {
        let engine = try await testEngine(FakeTransport([say("Hello"), say("Hello")]))
        let first = engine.newChat(), second = engine.newChat()
        for session in [first, second] {
            engine.send([.text("Hi")], in: session)
            await finish(session)
        }
        engine.remove([first.id])
        #expect(engine.chats.map(\.id) == [second.id] && engine.removed.count == 1)
        engine.restoreRemoved()
        #expect(engine.chats.count == 2)
        #expect(await engine.open(first.id)?.chat.messages.count == 2)
        engine.remove([first.id, second.id])
        engine.emptyBin()
        #expect(engine.chats.isEmpty && engine.removed.isEmpty)
        #expect(try engine.store.chat(first.id) == nil)
    }

    @Test func costs() throws {
        let price = try #require(Price(["prompt": "0.000003", "completion": "0.000015", "input_cache_read": "0.0000003"]))
        let guess = try #require(Cost(Usage(prompt: 1000, completion: 100, cached: 500), price: price))
        #expect(abs((guess.input ?? 0) - 0.00165) < 1e-9 && abs((guess.output ?? 0) - 0.0015) < 1e-9 && !guess.isExact)
        let real = try #require(Cost(Usage(prompt: 1000, completion: 100, cached: 500, cost: 0.0063), price: price))
        #expect(real.total == 0.0063 && real.isExact && abs((real.input ?? 0) - 0.0033) < 1e-9)
        #expect(Cost(Usage(prompt: 5), price: nil) == nil)
        #expect(Price(["prompt": "-1", "completion": "-1"]) == nil)
        let list = try ModelList(js(["data": [entry("a/b", "A: B")]]).data, checked: .now)
        #expect(list.price(of: "a/b:nitro")?.output == 0.000015 && list.price(of: "a/c") == nil)
        // The cost survives being saved, and adds up over steps
        let sum = Usage(prompt: 1, cost: 0.5) + Usage(prompt: 1, cost: 0.25)
        #expect(sum.cost == 0.75 && Usage(json: sum.json) == sum)
        #expect((Usage(prompt: 1) + Usage(prompt: 1)).cost == nil)
    }

    @Test func versions() async throws {
        let transport = FakeTransport([say("One"), say("Two"), say("Three")])
        let engine = try await testEngine(transport)
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        engine.regenerate(session.chat.messages[1].id, in: session)
        await finish(session)
        #expect(session.chat.nodes.count == 2)
        #expect(session.chat.nodes[1].messages.map(\.text) == ["One", "Two"])
        #expect(session.chat.messages[1].text == "Two")
        engine.select(0, of: session.chat.nodes[1].id, in: session)
        #expect(try engine.store.chat(session.id)?.messages[1].text == "One")
        engine.edit(session.chat.messages[0].id, [.text("Hey")], in: session)
        #expect(session.chat.nodes[0].messages.count == 2)
        engine.regenerate(session.chat.messages[0].id, in: session)
        await finish(session)
        #expect(session.chat.messages.map(\.text) == ["Hey", "Three"])
        engine.delete(session.chat.messages[1].id, in: session)
        #expect(session.chat.nodes.count == 1)
    }

    @Test func forking() async throws {
        let engine = try await testEngine(FakeTransport([say("A"), say("B"), say("C")]))
        let session = engine.newChat()
        let file = try engine.store.files.save(Data("pixels".utf8), extension: "png")
        engine.send([.text("1"), .image(file)], in: session)
        await finish(session)
        engine.send([.text("2")], in: session)
        await finish(session)
        engine.rename(session.id, "Plans")
        let fork = try #require(engine.fork(session.chat.messages[1].id, in: session))
        #expect(fork.chat.title == "Plans(1)")
        #expect(fork.chat.messages.map(\.text) == ["1", "A"])
        #expect(Set(fork.chat.nodes.map(\.id)).isDisjoint(with: session.chat.nodes.map(\.id)))
        let copy = try #require(fork.chat.messages[0].parts[1].url)
        #expect(copy != file)
        let again = try #require(engine.fork(fork.chat.messages[0].id, in: fork))
        #expect(again.chat.title == "Plans(2)")
        // The original keeps its picture after the fork is deleted, and the other way round
        engine.deleteChat(fork.id)
        #expect(engine.store.files.locate(copy).map { FileManager.default.fileExists(atPath: $0.path) } == false)
        #expect(engine.store.files.locate(file).map { FileManager.default.fileExists(atPath: $0.path) } == true)
        engine.send([.text("3")], in: again)
        await finish(again)
        #expect(again.chat.messages.map(\.text) == ["1", "3", "C"])
    }

    @Test func toolsRunAndWaitForAnswers() async throws {
        let transport = FakeTransport([
            call("eval_javascript", ["code": "1+1"]), say("It is 2"),
            call("ask_user", ["questions": [["id": "q", "question": "Which?"]]], id: "ask"), say("Blue it is"),
        ])
        var settings = testSettings()
        var assistant = settings.assistant
        assistant.localTools = [.javascript, .askUser]
        settings.update(assistant)
        var device = Device()
        device.javaScript = { ["result": .string("ran \($0)")] }
        let engine = try await testEngine(transport, settings, device: device)
        let session = engine.newChat()
        engine.send([.text("Sum")], in: session)
        await finish(session)
        let reply = session.chat.messages[1]
        #expect(reply.tools[0].outputText == #"{"result":"ran 1+1"}"#)
        #expect(reply.text == "It is 2")
        #expect(reply.stepCount == 2)
        #expect(reply.usage?.prompt == 30)
        #expect(reply.lastUsage?.prompt == 10)

        engine.send([.text("Colour?")], in: session)
        await finish(session)
        #expect(session.chat.isAwaitingApproval)
        #expect(transport.requests.count == 3)
        engine.decide(.answered(#"{"q":"Blue"}"#), tool: "ask", in: session)
        await finish(session)
        #expect(session.chat.messages[3].text == "Blue it is")
        #expect(session.chat.messages[3].tools[0].outputText == #"{"q":"Blue"}"#)
    }

    @Test func stoppingKeepsWhatArrived() async throws {
        let engine = try await testEngine(FakeTransport([.hang]))
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        while session.chat.messages.last?.text != "Half" { try await Task.sleep(for: .milliseconds(5)) }
        engine.stop(session)
        await finish(session)
        #expect(session.chat.messages.map(\.text) == ["Hi", "Half"])
        #expect(engine.failures.isEmpty)
        #expect(try engine.store.chat(session.id)?.messages.count == 2)
    }

    @Test func networkFailuresAreRetried() async throws {
        let transport = FakeTransport([.failure(URLError(.networkConnectionLost)), say("Back")])
        let engine = try await testEngine(transport)
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        #expect(session.chat.messages.last?.text == "Back")
        #expect(transport.requests.count == 2)

        transport.add(.status(401, ["error": ["message": "Bad key"]], [:]))
        engine.send([.text("Again")], in: session)
        await finish(session)
        #expect(engine.failures.map(\.message).first?.contains("Bad key") == true)
        #expect(session.chat.messages.last?.role == .user)
        #expect(transport.requests.count == 3)
        #expect(Retry.delay(after: APIError("x", status: 429, retryAfter: 90, limitSource: "openrouter_admission_control"), attempt: 0) == 60)
    }

    @Test func goingOnAfterTheLimit() async throws {
        let transport = FakeTransport([say("One, tw", reason: "length"), .status(500, ["error": ["message": "Broken"]], [:]), .json(["data": ["endpoints": []]]), say("o, three")])
        let engine = try await testEngine(transport)
        let session = engine.newChat()
        engine.send([.text("Count")], in: session)
        await finish(session)
        #expect(session.chat.messages.last?.isCutOff == true)
        #expect(try engine.store.chat(session.id)?.messages.last?.isCutOff == true)
        engine.goOn(session)
        await finish(session)
        // Nothing came, so the first part is still there to go on with
        let failure = try #require(engine.failedReply(in: session.id))
        #expect(session.chat.messages.last?.text == "One, tw" && session.chat.messages.last?.isCutOff == true)
        engine.retry(failure, in: session)
        #expect(engine.failures.isEmpty)
        await finish(session)
        #expect(session.chat.messages.map(\.text) == ["Count", "One, two, three"])
        #expect(session.chat.messages.last?.isCutOff == false && session.chat.messages.last?.parts.count == 1)
        let sent = try #require(transport.requests.last?.body?["messages"].array)
        #expect(sent.map { $0["role"].string } == ["user", "assistant", "user"])
        #expect(sent.last?["content"].string == Prompts.goOn)
        // Only what was cut off goes on
        engine.goOn(session)
        #expect(!session.isRunning)
    }

    @Test func thinkingBeforeGoingOn() {
        var message = Message.assistant("One, tw")
        message.add([Part(.reasoning(Reasoning("Where was I")))])
        #expect(message.parts.map { $0.reasoning != nil } == [true, false])
        message = .assistant("One, tw")
        message.add([Part(.reasoning(Reasoning("Where was I"))), .text("o")])
        #expect(message.parts.count == 2 && message.text == "One, two")
        message = Message(role: .assistant, parts: [Part(.tool(ToolCall(id: "a", name: "b", output: [.text("c")])))])
        message.add([.text("Done")])
        #expect(message.parts.count == 2)
    }

    @Test func retryingAFailedReply() async throws {
        let broken = FakeTransport.Answer.status(500, ["error": ["message": "Broken"]], [:]), online = FakeTransport.Answer.json(["data": ["endpoints": []]])
        let transport = FakeTransport([broken, online, say("First")])
        let engine = try await testEngine(transport)
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        engine.retry(try #require(engine.failedReply(in: session.id)), in: session)
        await finish(session)
        #expect(session.chat.messages.map(\.text) == ["Hi", "First"] && engine.failures.isEmpty)

        // Another version that fails is asked for again as another version
        transport.add(broken, online, say("Second"))
        engine.regenerate(session.chat.messages[1].id, in: session)
        await finish(session)
        #expect(session.chat.messages.last?.text == "First")
        let failure = try #require(engine.failedReply(in: session.id))
        #expect(failure.nodeID == session.chat.nodes[1].id)
        engine.retry(failure, in: session)
        await finish(session)
        #expect(session.chat.nodes.count == 2 && session.chat.nodes[1].messages.map(\.text) == ["First", "Second"])

        // A new message takes the place of the failure
        transport.add(broken, online, say("Third"))
        engine.send([.text("More")], in: session)
        await finish(session)
        #expect(engine.failures.count == 1)
        engine.send([.text("And more")], in: session)
        #expect(engine.failures.isEmpty)
        await finish(session)
        #expect(session.chat.messages.last?.text == "Third")
    }

    /// Answers given to the assistant's questions must survive a reply that breaks off after them
    @Test func retryingAfterATool() async throws {
        let transport = FakeTransport([
            call("ask_user", ["questions": [["id": "q", "question": "Which?"]]], id: "ask"),
            .lines([chunk("Bl"), "", #"data: {"error":{"message":"Broken"}}"#, ""]), .json(["data": ["endpoints": []]]), say("ue it is"),
        ])
        var settings = testSettings()
        var assistant = settings.assistant
        assistant.localTools = [.askUser]
        settings.update(assistant)
        let engine = try await testEngine(transport, settings)
        let session = engine.newChat()
        engine.send([.text("Colour?")], in: session)
        await finish(session)
        engine.decide(.answered(#"{"q":"Blue"}"#), tool: "ask", in: session)
        await finish(session)
        engine.retry(try #require(engine.failedReply(in: session.id)), in: session)
        await finish(session)
        #expect(session.chat.nodes.count == 2 && session.chat.nodes[1].messages.count == 1)
        #expect(session.chat.messages[1].text == "Blue it is")
        #expect(session.chat.messages[1].tools.map(\.outputText) == [#"{"q":"Blue"}"#])
    }

    @Test func compressing() async throws {
        var settings = testSettings()
        settings.autoCompress = true
        settings.compressThreshold = 0.8
        let transport = FakeTransport([say("Long", prompt: 900, completion: 10), .json([
            "choices": [["message": ["content": "<think>x</think>Summary"], "finish_reason": "stop"]],
        ]), say("Next")])
        let engine = try await testEngine(transport, settings, models: [entry("test/model", "Test Model", context: 1000)])
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        for _ in 0..<200 where session.chat.nodes.count < 3 { try await Task.sleep(for: .milliseconds(5)) }
        await finish(session)
        #expect(session.chat.messages.map(\.text) == ["Hi", "Long", "Summary"])
        #expect(session.chat.messages[2].isCheckpoint)
        engine.send([.text("Go on")], in: session)
        await finish(session)
        let sent = transport.requests[2].body?["messages"].array ?? []
        #expect(sent.count == 2)
        #expect(sent[0]["content"].string == "Summary")
        #expect(transport.requests[1].body?["messages"].array?.last?["content"].string?.contains("$locale") == false)
        #expect(engine.failures.isEmpty)
    }

    @Test func titles() async throws {
        var settings = testSettings()
        settings.autoTitle = true
        let engine = try await testEngine(FakeTransport([say("Hello"), .json(["choices": [["message": ["content": " Greetings "]]]])]), settings)
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        for _ in 0..<200 where session.chat.title.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(engine.chats.first?.title == "Greetings")
    }

    @Test func foldersAndMoves() async throws {
        let engine = try await testEngine(FakeTransport([say("A")]))
        engine.addFolder("Work")
        let folder = try #require(engine.folders.first)
        let session = engine.newChat(folder: folder.id)
        engine.send([.text("Hi")], in: session)
        await finish(session)
        #expect(engine.chats.first?.folderID == folder.id)
        engine.pin(session.id, true)
        #expect(engine.chats.first?.isPinned == true)
        engine.deleteFolder(folder.id)
        #expect(engine.chats.count == 1)
        #expect(engine.chats.first?.folderID == nil)
        let other = engine.settings.assistants[1]
        engine.move(session.id, toAssistant: other.id)
        #expect(engine.chats.isEmpty)
        engine.settings.assistantID = other.id
        #expect(engine.chats.count == 1)
    }

    @Test func searching() async throws {
        let engine = try await testEngine(FakeTransport([say("The capital is Lisbon, by the sea")]))
        let session = engine.newChat()
        engine.send([.text("Portugal?")], in: session)
        await finish(session)
        #expect(try engine.store.search("lisb sea").map(\.chatID) == [session.id])
        #expect(try engine.store.search("lisb").first?.snippet.contains("[Lisbon]") == true)
        #expect(try engine.store.search("\" OR x").isEmpty)
        #expect(try engine.store.search("lisbon", assistants: ["other"]).isEmpty)
        engine.delete(session.chat.messages[1].id, in: session)
        #expect(try engine.store.search("lisbon").isEmpty)
    }

    @Test func choicesStayOnStartedChats() async throws {
        let second = "test/second"
        let engine = try await testEngine(FakeTransport([say("A")]))
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        engine.setModel(second, in: session)
        engine.setReasoning(.high, in: session)
        #expect(engine.model(of: session.chat)?.slug == "test/second")
        #expect(engine.settings.assistant.modelID == nil)
        #expect(engine.settings.assistant.reasoning != .high)
        let fresh = engine.newChat()
        #expect(engine.model(of: fresh.chat)?.slug == "test/model")
        engine.setModel(second, in: fresh)
        #expect(engine.settings.assistant.modelID == second)
    }
}

/// Apple's model on the iPhone is a made-up one here
@MainActor struct DeviceTitleTests {
    private func chat(_ title: @escaping @Sendable (String) async throws -> String, _ answers: FakeTransport.Answer...) async throws -> (Session, FakeTransport) {
        var settings = testSettings()
        settings.autoTitle = true
        settings.titlesOnDevice = true
        settings.fastModelID = "test/second"
        var device = Device()
        device.title = title
        let transport = FakeTransport(answers)
        let engine = try await testEngine(transport, settings, device: device)
        let session = engine.newChat()
        engine.send([.text("What is yeast?")], in: session)
        await finish(session)
        for _ in 0..<400 where session.chat.title.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        return (session, transport)
    }

    @Test func writtenOnTheDevice() async throws {
        let (session, transport) = try await chat({ $0.contains("[USER]: What is yeast?") ? "\n\"All About Yeast.\"\nIt is a title." : "Wrong" }, say("A fungus"))
        #expect(session.chat.title == "All About Yeast")
        #expect(transport.requests.count == 1)
    }

    @Test func theModelOfTheChatTakesItsPlace() async throws {
        let (session, transport) = try await chat({ _ in throw APIError("Refused") }, say("A fungus"), .json(["choices": [["message": ["content": "Yeast"]]]]))
        #expect(session.chat.title == "Yeast")
        #expect(transport.requests.last?.body?["model"].string == "test/model")
    }
}
