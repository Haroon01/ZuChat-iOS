import Foundation
import Testing
@testable import ZuChatCore

/// Lets so many chats be deleted, and the next ones only once it is open. So a test finds the work in the middle, however slow the machine is.
private actor Gate {
    private var left: Int
    private var isOpen = false
    init(after count: Int) { left = count }
    func open() { isOpen = true }

    func pass() async throws {
        if left > 0 { return left -= 1 }
        while !isOpen { try await Task.sleep(for: .milliseconds(5)) }
    }
}

/// Deleting assistants: gone at once, and the work goes on behind
@MainActor struct DeletingTests {
    private let names = ["One", "Two", "Three", "Four"]

    /// Four assistants with two chats, a folder and a memory each. Every chat has a file of its own, and one that all of them have
    private func engine(_ transport: FakeTransport = FakeTransport(), _ change: (inout Settings) -> Void = { _ in }) async throws -> Engine {
        var settings = testSettings()
        settings.assistants = names.map { name in
            var assistant = Assistant(name: name)
            assistant.id = name
            return assistant
        }
        settings.assistantID = "One"
        change(&settings)
        let engine = try await testEngine(transport, settings)
        let shared = try engine.store.files.save(Data([0]), extension: "png")
        for name in names {
            for title in ["First", "Second"] {
                let own = try engine.store.files.save(Data([1]), extension: "png")
                var chat = Chat(assistantID: name, title: "\(title) of \(name)")
                chat.nodes = [Node(Message(role: .user, parts: [.text("A question for \(name)"), .image(own), .image(shared)])), Node(.assistant("An answer"))]
                try engine.store.save(chat)
            }
            try engine.store.addFolder("Folder", to: name)
            try engine.store.writeMemory(name, "/profile.md", "- Likes \(name)")
        }
        engine.reload()
        return engine
    }

    private func left(_ store: Store, of id: ID) throws -> Int {
        try store.chats(of: id).count + store.folders(of: id).count + store.memories(id).count
    }

    private func wait(_ done: () throws -> Bool) async throws {
        for _ in 0..<6000 where try !done() { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func severalGoOneAfterAnother() async throws {
        let engine = try await engine(), store = engine.store
        var gone: [ID] = []
        engine.onDeleted = { gone += $0 }
        let gate = Gate(after: 0)
        engine.beforeDeleting = gate.pass
        engine.deleteAssistant("Two")
        engine.deleteAssistant("Three")
        #expect(engine.settings.assistants.map(\.id) == ["One", "Four"], "At once")
        #expect(try left(store, of: "Three") == 4, "Nothing waited for the work")
        #expect(engine.leavingIDs == ["Two", "Three"])
        #expect(engine.searchedAssistants == ["One", "Four"], "Not found any more")
        let chat = try #require(try store.chats(of: "Three").first)
        #expect(await engine.open(chat.id) == nil)
        await gate.open()
        await engine.finishDeleting()
        for id in ["Two", "Three"] { #expect(try left(store, of: id) == 0) }
        for id in ["One", "Four"] { #expect(try left(store, of: id) == 4) }
        #expect(gone.count == 4)
        #expect(store.files.list().count == 5, "Their own files go, and the one of all stays")
        #expect(try store.unusedFiles().isEmpty)
        #expect(try store.search("question").count == 4)
        #expect(try store.database.rows("SELECT COUNT(*) FROM search.message") { $0.int(0) } == [8], "The index is tidy too")
        #expect(engine.leavingIDs.isEmpty && engine.searchedAssistants == nil)
        #expect(try store.departures().isEmpty)
        #expect(try store.loadSettings().assistants.map(\.id) == ["One", "Four"])
    }

    @Test func theLastOneStays() async throws {
        let engine = try await engine()
        let gate = Gate(after: 0)
        engine.beforeDeleting = gate.pass
        for name in names { engine.deleteAssistant(name) }
        #expect(engine.settings.assistants.map(\.id) == ["Four"], "Those that are going do not count")
        #expect(engine.settings.assistantID == "Four")
        await gate.open()
        await engine.finishDeleting()
        #expect(try left(engine.store, of: "Four") == 4)
    }

    @Test func neverOnToAPrivateOne() async throws {
        let engine = try await engine { $0.assistants[1].isPrivate = true }
        engine.deleteAssistant("One")
        #expect(engine.settings.assistantID == "Three")
        #expect(engine.chats.allSatisfy { $0.assistantID == "Three" } && engine.chats.count == 2)
        await engine.finishDeleting()
    }

    @Test func finishedAtTheNextLaunch() async throws {
        let engine = try await engine(), store = engine.store
        let before = engine.settings
        engine.beforeDeleting = Gate(after: 1).pass
        engine.deleteAssistant("Two")
        engine.deleteAssistant("Three")
        try await wait { try store.chats(of: "Two").count == 1 }
        await engine.interruptDeleting()
        #expect(try store.chats(of: "Two").count == 1, "Cut short in the middle")
        #expect(engine.settings.assistants.count == 2, "Being cut short is no failure")
        // Ended before the settings were written, which is the worst moment
        try store.save(before)
        let next = try Engine(store: store, transport: FakeTransport())
        #expect(next.settings.assistants.map(\.id) == ["One", "Four"])
        await next.finishDeleting()
        for id in ["Two", "Three"] { #expect(try left(store, of: id) == 0) }
        #expect(store.files.list().count == 5, "Also the files of chats that had gone before")
        #expect(try store.loadSettings().assistants.map(\.id) == ["One", "Four"])
        #expect(try store.departures().isEmpty)
    }

    @Test func aFailureBringsItBack() async throws {
        let engine = try await engine(), store = engine.store
        try store.database.script("""
            CREATE TRIGGER no BEFORE DELETE ON ConversationEntity WHEN old.title = 'Second of Two' BEGIN SELECT RAISE(ABORT, 'not this one'); END;
            """)
        var problems: [String] = []
        engine.onDeleteFailed = { problems.append($0.title + ": " + $1.localizedDescription) }
        engine.deleteAssistant("Two")
        engine.deleteAssistant("Three")
        await engine.finishDeleting()
        #expect(engine.settings.assistants.map(\.id) == ["One", "Two", "Four"], "In its old place, and the next one went on")
        #expect(problems.count == 1 && problems[0].contains("Two") && problems[0].contains("not this one"))
        #expect(try left(store, of: "Three") == 0)
        #expect(try store.chats(of: "Two").map(\.title).contains("Second of Two"))
        #expect(try store.departures().isEmpty)
        #expect(try store.loadSettings().assistants.count == 3)
        // It can be used again
        try store.writeMemory("Two", "/topics/new.md", "- New")
        #expect(try store.memory("Two", "/topics/new.md") != nil)
    }

    @Test func nothingIsWrittenBack() async throws {
        let transport = FakeTransport([.hang])
        let engine = try await engine(transport), store = engine.store
        let session = engine.newChat()
        engine.send([.text("Hello")], in: session)
        try await wait { session.replyID != nil }
        let task = try #require(session.task), chat = session.chat
        engine.deleteAssistant("One")
        // What was under way ends later, and so does a memory that was being sorted
        await engine.finishDeleting()
        await task.value
        _ = try store.writeMemory("One", "/profile.md", "- Back again")
        try store.addFolder("Late", to: "One")
        try store.save(chat)
        #expect(try left(store, of: "One") == 0)
    }

    @Test func aBackupMeanwhileLeavesItOut() async throws {
        let engine = try await engine(), store = engine.store
        let gate = Gate(after: 1)
        engine.beforeDeleting = gate.pass
        let before = engine.settings
        engine.deleteAssistant("Two")
        try await wait { try store.chats(of: "Two").count == 1 }
        // With settings from a moment before, as a backup that had just begun has them
        let archive = try store.createBackup(.init(), settings: before, launches: 1)
        #expect(!engine.leavingIDs.isEmpty, "The delete is still going on")
        await gate.open()
        await engine.finishDeleting()
        let other = try Store(temporaryFolder())
        let restored = try other.restore(archive, .init(), keeping: Settings())
        #expect(restored.settings?.assistants.map(\.id) == ["One", "Three", "Four"])
        #expect(try left(other, of: "Two") == 0)
        #expect(try left(other, of: "One") == 4)
        #expect(try other.files.list().count == 7 && other.unusedFiles().isEmpty)
    }

    @Test func restoringMeanwhileBringsAllOfItBack() async throws {
        let engine = try await engine(), store = engine.store
        let archive = try store.createBackup(.init(), settings: engine.settings, launches: 1)
        engine.beforeDeleting = Gate(after: 1).pass
        engine.deleteAssistant("Two")
        try await wait { try store.chats(of: "Two").count == 1 }
        _ = try await engine.restore(archive, .init())
        await engine.finishDeleting()
        #expect(engine.settings.assistants.map(\.id) == names)
        #expect(try left(store, of: "Two") == 4)
        #expect(try store.departures().isEmpty)
        try store.writeMemory("Two", "/topics/new.md", "- New")
        #expect(try store.memories("Two").count == 2)
    }

    /// A chat with very many messages must not hold up those who read
    @Test func othersCanReadMeanwhile() async throws {
        let engine = try await engine(), store = engine.store
        var long = Chat(assistantID: "Two", title: "Long")
        long.nodes = (0..<1500).map { Node(.user("Message \($0) " + String(repeating: "words and more ", count: 30))) }
        try store.save(long)
        engine.deleteAssistant("Two")
        var slowest = Duration.zero
        let clock = ContinuousClock()
        while !engine.leavingIDs.isEmpty {
            slowest = max(slowest, try clock.measure { _ = try store.chats(of: "One") })
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(slowest < .milliseconds(250), "Took \(slowest)")
        #expect(try left(store, of: "Two") == 0)
    }
}
