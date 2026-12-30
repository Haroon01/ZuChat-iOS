import Foundation
import Testing
@testable import ZuChatCore

@MainActor struct TemporaryTests {
    private func settings() -> Settings {
        var settings = testSettings()
        settings.autoTitle = true
        var assistant = settings.assistant
        assistant.memory = true
        assistant.recentChats = true
        settings.update(assistant)
        return settings
    }

    private func exists(_ file: String, _ engine: Engine) -> Bool { engine.store.files.locate(file).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    @Test func nothingIsWrittenDown() async throws {
        let transport = FakeTransport([say("Hello"), say("Again")])
        let engine = try await testEngine(transport, settings())
        let session = engine.newChat(temporary: true)
        let picture = try engine.store.files.save(Data([1]), extension: "jpg"), unsent = try engine.store.files.save(Data([2]), extension: "jpg")
        engine.send([.text("A secret"), .image(picture)], in: session)
        await finish(session)
        engine.send([.text("More")], in: session)
        await finish(session)
        session.attachments = [.image(unsent)]
        engine.saveAll()
        #expect(session.chat.messages.count == 4 && session.chat.title.isEmpty && engine.failures.isEmpty)
        #expect(!session.isSaved && engine.chats.isEmpty)
        #expect(try engine.store.chat(session.id) == nil && engine.store.count("ConversationEntity") == 0 && engine.store.search("secret").isEmpty)
        #expect(engine.fork(session.chat.messages[1].id, in: session) == nil)
        // It has its memories, but cannot change them
        let tools = transport.requests[0].body?["tools"].array?.compactMap { $0["function"]["name"].string } ?? []
        #expect(tools.contains("memory_read") && tools.contains("memory_list") && tools.contains("recent_chats"))
        #expect(!tools.contains { MemoryTools.writes.contains($0) })
        #expect(transport.requests[0].body?["messages"][0]["content"].string?.contains(Prompts.temporary) == true)
        #expect(engine.memory.status.isEmpty && transport.requests.count == 2)
        // What it cost still counts
        #expect(try engine.store.usage(.week, settings: engine.settings, models: engine.models).total.total == 30)
        #expect(exists(picture, engine) && exists(unsent, engine))
        engine.close(except: engine.newChat().id)
        #expect(engine.sessions[session.id] == nil && !exists(picture, engine) && !exists(unsent, engine))
        #expect(!FileManager.default.fileExists(atPath: engine.store.files.root.deletingLastPathComponent().appending(path: "temporary.json").path))
    }

    @Test func leavingStopsTheReply() async throws {
        let engine = try await testEngine(FakeTransport([say("Hello")]), settings())
        let session = engine.newChat(temporary: true)
        engine.send([.text("Hi")], in: session)
        let task = session.task
        engine.close(except: nil)
        #expect(task?.isCancelled == true && engine.sessions.isEmpty)
        await task?.value
        #expect(engine.chats.isEmpty && engine.failures.isEmpty)
    }

    /// iOS ended the app, so nobody closed the chat
    @Test func filesGoAtTheNextLaunch() async throws {
        let folder = temporaryFolder()
        let store = try Store(folder)
        try store.save(settings())
        let file = try store.files.save(Data([1]), extension: "jpg"), other = try store.files.save(Data([2]), extension: "jpg")
        do {
            let engine = try Engine(store: store, transport: FakeTransport([]))
            engine.newChat(temporary: true).attachments = [.image(file)]
        }
        let engine = try Engine(store: Store(folder), transport: FakeTransport([]))
        #expect(!exists(file, engine) && exists(other, engine) && engine.chats.isEmpty)
    }

    @Test func keeping() async throws {
        let transport = FakeTransport([say("Hello"), .json(["choices": [["message": ["content": "Greetings"]]]])])
        let engine = try await testEngine(transport, settings())
        let session = engine.newChat(temporary: true)
        let picture = try engine.store.files.save(Data([1]), extension: "jpg"), dropped = try engine.store.files.save(Data([2]), extension: "jpg")
        engine.send([.text("Hi"), .image(picture), .image(dropped)], in: session)
        await finish(session)
        engine.edit(session.chat.messages[0].id, [.text("Hi"), .image(picture)], in: session)
        engine.keep(session)
        #expect(!session.isTemporary && session.isSaved && engine.chats.map(\.id) == [session.id])
        #expect(try engine.store.chat(session.id)?.messages.map(\.text) == session.chat.messages.map(\.text))
        for _ in 0..<400 where session.chat.title.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(engine.chats.first?.title == "Greetings")
        #expect(engine.memory.status[engine.settings.assistant.memoryID]?.pendingTurns == 1)
        engine.close(except: nil)
        #expect(exists(picture, engine))
        #expect(await engine.open(session.id)?.chat.messages.count == 2)
    }

    @Test func keepingWhileItIsWritten() async throws {
        let engine = try await testEngine(FakeTransport([say("Hello")]), testSettings())
        let session = engine.newChat(temporary: true)
        engine.send([.text("Hi")], in: session)
        #expect(session.isRunning)
        engine.keep(session)
        #expect(engine.chats.count == 1)
        await finish(session)
        #expect(try engine.store.chat(session.id)?.messages.map(\.text) == ["Hi", "Hello"])
    }

    /// The ghost was tapped by accident
    @Test func keepingAnEmptyOne() async throws {
        let engine = try await testEngine(FakeTransport([]), testSettings())
        let session = engine.newChat(temporary: true)
        engine.keep(session)
        #expect(!session.isTemporary && !session.isSaved && engine.chats.isEmpty)
    }
}
