import Foundation
import Testing
@testable import ZuChatCore

@MainActor struct PrivateTests {
    private func chat(_ assistant: ID, _ title: String, _ parts: [Part], age: TimeInterval = 0, in store: Store) throws -> Chat {
        var chat = Chat(assistantID: assistant, title: title, nodes: [Node(Message(role: .user, parts: parts))])
        chat.createdAt = .now.addingTimeInterval(-age - 60)
        chat.updatedAt = .now.addingTimeInterval(-age)
        try store.save(chat)
        return chat
    }

    @Test func memoriesAreNeverShared() async throws {
        var settings = testSettings()
        var assistant = settings.assistant
        assistant.memory = true
        assistant.sharedMemory = true
        #expect(assistant.memoryID == Assistant.sharedMemoryID)
        assistant.isPrivate = true
        settings.update(assistant)
        #expect(assistant.memoryID == assistant.id, "Whatever the other switch says")
        let transport = FakeTransport([say("Hello")])
        let engine = try await testEngine(transport, settings)
        try engine.store.writeMemory(Assistant.sharedMemoryID, "/topics/travel.md", "- Likes trains")
        let session = engine.newChat()
        engine.send([.text("Hi")], in: session)
        await finish(session)
        #expect(session.chat.messages.count == 2)
        #expect(transport.requests[0].body?.text.contains("travel.md") == false)
        #expect(try engine.store.memories(Assistant.sharedMemoryID).count == 1, "The shared ones stay")
    }

    @Test func theAppStartsOnAnotherAssistant() {
        var settings = Settings()
        let first = settings.assistants[0].id, second = settings.assistants[1].id
        settings.assistantID = second
        #expect(settings.startAssistant.id == second, "The last one used")
        settings.startAssistantID = first
        #expect(settings.startAssistant.id == first)
        settings.assistants[0].isPrivate = true
        #expect(settings.startAssistant.id == second, "A private one cannot be chosen")
        settings.assistantID = first
        #expect(settings.startAssistant.id == second)
        settings.startAssistantID = "gone"
        #expect(settings.startAssistant.id == second)
        settings.assistants[1].isPrivate = true
        #expect(settings.startAssistant.id == first, "There is no other")
    }

    @Test func searchesLeaveThemOut() throws {
        let store = try Store(temporaryFolder())
        var settings = Settings()
        let open = settings.assistants[0].id, hidden = settings.assistants[1].id
        let shared = try store.files.save(Data([1]), extension: "png"), secret = try store.files.save(Data([2]), extension: "png")
        let mine = try chat(open, "Trains", [.text("The secret garden"), .image(shared)], in: store)
        let other = try chat(hidden, "Letters", [.text("A secret letter"), .image(shared), .image(secret)], in: store)
        #expect(settings.searchedAssistants == nil)
        #expect(try Set(store.searchChats("secret", assistants: settings.searchedAssistants).keys) == [mine.id, other.id])
        settings.assistants[1].isPrivate = true
        #expect(try Set(store.searchChats("secret", assistants: settings.searchedAssistants).keys) == [mine.id])
        #expect(try Set(store.searchChats("secret", assistants: [hidden]).keys) == [other.id], "Its own search still finds them")
        #expect(try store.files(onlyOf: [hidden]) == [String(secret.split(separator: "/").last!)])
    }

    @Test func chatsAreDeletedInTime() async throws {
        var settings = testSettings()
        settings.assistants[1].isPrivate = true
        settings.assistants[1].chatLife = .day
        settings.assistantID = settings.assistants[1].id
        let open = settings.assistants[0].id, hidden = settings.assistants[1].id
        let engine = try await testEngine(FakeTransport(), settings), store = engine.store
        let file = try store.files.save(Data([1]), extension: "png")
        let hour = 3600.0
        let old = try chat(hidden, "Old", [.text("Old"), .image(file)], age: 25 * hour, in: store)
        let new = try chat(hidden, "New", [.text("New")], age: 23 * hour, in: store)
        let other = try chat(open, "Other", [.text("Other")], age: 400 * hour, in: store)
        engine.reload()
        engine.deleteExpired(except: old.id)
        #expect(engine.chats.count == 2, "The one on screen stays")
        _ = await engine.open(old.id)
        engine.deleteExpired()
        #expect(try store.chat(old.id) == nil && engine.sessions[old.id] == nil && engine.chats.map(\.id) == [new.id])
        #expect(store.files.locate(file).map { FileManager.default.fileExists(atPath: $0.path) } != true)
        #expect(try store.chat(other.id) != nil)
        engine.saveAll()
        #expect(try store.chat(old.id) == nil, "Nothing brings it back")

        // Not private any more, or without a time
        engine.settings.assistants[1].isPrivate = false
        engine.deleteExpired(at: .now.addingTimeInterval(1000 * hour))
        engine.settings.assistants[1].isPrivate = true
        engine.settings.assistants[1].chatLife = nil
        engine.deleteExpired(at: .now.addingTimeInterval(1000 * hour))
        #expect(try store.chat(new.id) != nil)
        engine.settings.assistants[1].chatLife = .hour
        engine.deleteExpired(at: .now.addingTimeInterval(1000 * hour))
        #expect(try store.chat(new.id) == nil && store.chat(other.id) != nil)
    }
}
