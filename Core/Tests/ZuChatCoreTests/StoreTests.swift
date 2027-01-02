import Foundation
import Testing
@testable import ZuChatCore

struct StoreTests {
    private func sample(_ store: Store) throws -> Chat {
        let file = try store.files.save(Data("picture".utf8), extension: "png")
        let folder = try store.addFolder("Holiday", to: Assistant.defaultID)
        var chat = Chat(assistantID: Assistant.defaultID, title: "Trip", folderID: folder.id)
        chat.nodes = [Node(Message(role: .user, parts: [.text("Where to?"), .image(file)])), Node(.assistant("Porto"))]
        try store.save(chat)
        try store.writeMemory(Assistant.defaultID, "/topics/travel.md", "- Likes trains")
        try store.record(Usage(prompt: 100, completion: 20, cached: 50), for: .chat, modelID: "m", modelName: "some/model")
        return chat
    }

    @Test func zipFiles() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "a.zip")
        let long = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* $0 >> 3) })
        let writer = try ZipWriter(url)
        try writer.add("empty.txt", Data())
        try writer.add("folder/long.bin", long)
        try writer.add("é.png", Data([1, 2, 3]))
        try writer.finish()
        let reader = try ZipReader(url)
        #expect(reader.entries.map(\.name) == ["empty.txt", "folder/long.bin", "é.png"])
        #expect(try reader.read("empty.txt") == Data())
        #expect(try reader.read("folder/long.bin") == long)
        #expect(try reader.read("é.png") == Data([1, 2, 3]))
        var damaged = try Data(contentsOf: url)
        damaged[1000] ^= 0xFF
        #expect(throws: (any Error).self) { try ZipReader(damaged).read("folder/long.bin") }
        #expect(throws: APIError.self) { try ZipReader(Data("no zip".utf8)) }
    }

    @Test func backupAndRestore() throws {
        let store = try Store(temporaryFolder())
        let chat = try sample(store)
        var settings = testSettings()
        settings.raw.set("somethingAndroidOnly", ["kept": true])
        let archive = try store.createBackup(.init(), settings: settings, launches: 7)
        #expect(archive.lastPathComponent.hasPrefix("backup_"))
        #expect(Set(try ZipReader(archive).entries.map { $0.name.split(separator: "/")[0] }) == ["settings.json", "rikka_hub.db", "upload"])

        let other = try Store(temporaryFolder())
        let old = try sample(other)
        let result = try other.restore(archive, .init(), keeping: Settings())
        #expect(result.launches == 7)
        #expect(result.chats == 1 && result.messages == 2 && result.files == 1)
        #expect(result.settings?.apiKey == "test-key")
        #expect(result.settings?.raw["somethingAndroidOnly"]["kept"].bool == true)
        #expect(result.settings?.raw["launchCount"].isNull == true)
        #expect(try other.chat(old.id) == nil)
        let restored = try #require(try other.chat(chat.id))
        #expect(restored.messages.map(\.text) == ["Where to?", "Porto"])
        #expect(try other.folders(of: Assistant.defaultID).map(\.name) == ["Holiday"])
        #expect(restored.folderID == chat.folderID)
        let picture = try #require(restored.messages[0].parts[1].url.flatMap(other.files.locate))
        #expect(try Data(contentsOf: picture) == Data("picture".utf8))
        #expect(try other.memories(Assistant.defaultID).map(\.path) == ["/topics/travel.md"])
        #expect(try other.search("porto").count == 1)
        #expect(try other.usage(.all, settings: Settings()).total.total == 120)
        #expect(try other.unusedFiles().isEmpty)

        // Chats without files, and settings alone
        #expect(try other.restore(archive, .init(chats: false, files: false), keeping: Settings()).chats == 0)
        #expect(try other.chat(chat.id) != nil)
    }

    /// Android still has the haptics while writing and the moving colours, so a backup must not lose them
    @Test func settingsOfRemovedFeaturesAreKept() throws {
        let store = try Store(temporaryFolder())
        var settings = testSettings()
        settings.raw.set("displaySetting", ["enableMessageGenerationHapticEffect": true])
        var assistant = settings.assistants[0]
        assistant.raw.set("useGradientBackground", true)
        settings.assistants[0] = assistant
        let archive = try store.createBackup(.init(), settings: settings, launches: 1)
        var restored = try #require(try Store(temporaryFolder()).restore(archive, .init(), keeping: Settings()).settings)
        restored.display.codeWraps = true
        restored.assistants[0].name = "Renamed"
        #expect(restored.raw["displaySetting"]["enableMessageGenerationHapticEffect"].bool == true)
        #expect(restored.assistants[0].raw["useGradientBackground"].bool == true)
    }

    /// The Android app's search index uses a tokenizer that iOS does not have
    @Test func androidBackup() throws {
        let database = try #require(Bundle.module.url(forResource: "android", withExtension: "db", subdirectory: "Fixtures"))
        let url = temporaryFolder().appendingPathExtension("zip")
        let zip = try ZipWriter(url)
        try zip.add("settings.json", testSettings().raw.data)
        try zip.add("rikka_hub.db", Data(contentsOf: database))
        try zip.finish()
        let store = try Store(temporaryFolder())
        let result = try store.restore(url, .init(), keeping: Settings())
        #expect(result.chats == 1 && result.messages == 2)
        #expect(try store.chat("c1")?.messages.map(\.text) == ["Where to?", "Porto"])
        #expect(try store.chat("c1")?.folderID == "f1")
        #expect(try store.folders(of: Assistant.defaultID).map(\.name) == ["Holiday"])
        #expect(try store.search("porto").count == 1)
        #expect(try store.searchChats("port").keys.sorted() == ["c1"])
        #expect(try store.searchChats("port", assistants: ["other"]).isEmpty && store.searchChats("").isEmpty)
        #expect(try store.usage(.all, settings: Settings()).total.total == 11)
        // What came from Android can be backed up and restored again here
        let again = try Store(temporaryFolder())
        #expect(try again.restore(store.createBackup(.init(), settings: testSettings(), launches: 1), .init(), keeping: Settings()).messages == 2)
    }

    @Test func privateKeyboardPerAssistant() throws {
        var settings = testSettings()
        settings.assistants = [Assistant(name: "Normal", id: "a"), Assistant(name: "Private", id: "b")]
        let store = try Store(temporaryFolder())
        let old = try store.createBackup(.init(), settings: settings, launches: 1)
        settings.assistants[1].privateKeyboard = true
        #expect(!settings.usesPrivateKeyboard(for: "a") && settings.usesPrivateKeyboard(for: "b") && !settings.usesPrivateKeyboard(for: nil))
        // A backup that does not know the switch leaves it as it is
        let restored = try #require(try store.restore(old, .init(), keeping: settings).settings)
        #expect(!restored.usesPrivateKeyboard(for: "a") && restored.usesPrivateKeyboard(for: "b"))
        settings.display.privateKeyboard = true
        #expect(settings.usesPrivateKeyboard(for: "a") && settings.usesPrivateKeyboard(for: nil))
    }

    @Test func automaticBackupsAreDue() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var plan = AutoBackup()
        plan.isOn = true
        #expect(!plan.isDue(now), "There is no folder")
        plan.choose(Data([1]), name: "Backups")
        #expect(plan.isDue(now), "There never was one")
        for (interval, hours) in [(AutoBackup.Interval.halfDay, 12.0), (.day, 24), (.week, 168)] {
            plan.interval = interval
            plan.last = now.addingTimeInterval(-hours * 3600 + 60)
            #expect(!plan.isDue(now))
            plan.last = now.addingTimeInterval(-hours * 3600)
            #expect(plan.isDue(now))
        }
        plan.interval = .month
        plan.last = now.addingTimeInterval(-27 * 86400)
        #expect(!plan.isDue(now))
        plan.last = now.addingTimeInterval(-31 * 86400)
        #expect(plan.isDue(now))
        plan.last = now.addingTimeInterval(86400)
        #expect(plan.isDue(now), "The clock was set back")
        plan.isOn = false
        #expect(!plan.isDue(now))
    }

    @Test func rollingBackupsDeleteOnlyTheirOwn() throws {
        let store = try Store(temporaryFolder()), manager = FileManager.default
        let chat = try sample(store)
        let folder = temporaryFolder()
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        // Not made by the app itself, however much it looks like it
        for name in ["backup_20200101_000000.zip", "notes.txt"] { try Data("mine".utf8).write(to: folder.appending(path: name)) }
        var plan = AutoBackup()
        plan.choose(Data([1]), name: "Backups")
        func files() throws -> Set<String> { Set(try manager.contentsOfDirectory(atPath: folder.path)) }
        let archive = try store.createBackup(.init(), settings: testSettings(), launches: 1)
        for _ in 1...4 { try plan.add(archive, to: folder) }
        #expect(try files().count == 6, "Without rolling backups all are kept")
        plan.isRolling = true
        plan.keeps = 2
        try plan.add(archive, to: folder)
        #expect(try files() == Set(["backup_20200101_000000.zip", "notes.txt"] + plan.made) && plan.made.count == 2)
        // The newest can be restored
        let other = try Store(temporaryFolder())
        #expect(try other.restore(folder.appending(path: plan.made[1]), .init(), keeping: Settings()).chats == 1)
        #expect(try other.chat(chat.id) != nil)

        // Nothing goes when a new one cannot be written
        let before = plan
        #expect(throws: (any Error).self) { try plan.add(folder.appending(path: "gone.zip"), to: folder) }
        #expect(plan == before && (try? files().count) == 4)
        #expect(throws: APIError.self) { try plan.add(archive, to: folder.appending(path: "missing")) }
        // Another folder starts anew
        plan.choose(Data([2]), name: "Other")
        #expect(plan.made.isEmpty)
        #expect(try JSONDecoder().decode(AutoBackup.self, from: JSONEncoder().encode(before)) == before)
    }

    @Test func damagedBackupsChangeNothing() throws {
        let store = try Store(temporaryFolder())
        let chat = try sample(store)
        let url = temporaryFolder().appendingPathExtension("zip")
        let zip = try ZipWriter(url)
        try zip.add("settings.json", testSettings().raw.data)
        try zip.add("rikka_hub.db", Data(repeating: 9, count: 5000))
        try zip.finish()
        #expect(throws: (any Error).self) { try store.restore(url, .init(), keeping: Settings()) }
        #expect(try store.chat(chat.id) != nil)
        let evil = try ZipWriter(url)
        try evil.add("upload/../../x", Data("x".utf8))
        try evil.finish()
        #expect(throws: (any Error).self) { try store.restore(url, .init(), keeping: Settings()) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.files.root.deletingLastPathComponent().path)
            .allSatisfy { !$0.hasPrefix("restore-") })
    }

    /// A backup of a version from before memory files, usage records and separate message rows
    @Test func oldBackups() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = try Database(folder.appending(path: "old.db"))
        try old.script("""
            CREATE TABLE ConversationEntity (id TEXT PRIMARY KEY, assistant_id TEXT, title TEXT, nodes TEXT, create_at INTEGER,
                update_at INTEGER, truncate_index INTEGER, is_pinned INTEGER);
            CREATE TABLE MemoryEntity (id INTEGER PRIMARY KEY, assistant_id TEXT, content TEXT);
            INSERT INTO MemoryEntity VALUES (1, 'a', 'Likes tea'), (2, 'a', 'Lives in Leeds');
            """)
        func message(_ role: String, _ parts: JSON, _ extra: [String: JSON] = [:]) -> JSON {
            .object(["id": .string(newID()), "role": .string(role), "parts": parts, "createdAt": "2025-03-01T10:00:00"].merging(extra) { $1 })
        }
        let nodes: JSON = [
            ["id": "n1", "messages": [message("user", [["type": "text", "text": "Weather?"]])], "selectIndex": 0],
            ["id": "n2", "messages": [message("assistant", [["type": "tool_call", "toolCallId": "t", "toolName": "w", "arguments": "{}"]])], "selectIndex": 0],
            ["id": "n3", "messages": [message("tool", [["type": "tool", "toolCallId": "t", "toolName": "w", "input": "{}", "output": [["type": "text", "text": "Rain"]]]])], "selectIndex": 0],
            ["id": "n4", "messages": [message("assistant", [["type": "text", "text": "It rains"]], ["usage": ["promptTokens": 5, "completionTokens": 6]])], "selectIndex": 0],
        ]
        try old.run("INSERT INTO ConversationEntity VALUES ('c', 'a', 'Old', ?, 1000, 2000, -1, 1)", [.text(nodes.text)])
        let url = folder.appending(path: "old.zip")
        let zip = try ZipWriter(url)
        try zip.add("rikka_hub.db", Data(contentsOf: old.url))
        try zip.finish()

        let store = try Store(temporaryFolder())
        #expect(try store.restore(url, .init(), keeping: Settings()).chats == 1)
        let chat = try #require(try store.chat("c"))
        #expect(chat.isPinned)
        #expect(chat.nodes.count == 2)
        #expect(chat.messages[1].tools[0].outputText == "Rain")
        #expect(chat.messages[1].text == "It rains")
        #expect(try store.chats().first?.preview == "It rains")
        #expect(try store.memories("a").first?.body == "- [stated] Likes tea\n- [stated] Lives in Leeds")
        #expect(try store.usage(.all, settings: Settings()).total.total == 11)
    }

    @Test func memoryWrites() async throws {
        let store = try Store(temporaryFolder())
        let tools = MemoryTools.build(store, bank: "b")
        func run(_ name: String, _ input: JSON) async throws -> JSON {
            let tool = try #require(tools.first { $0.name == name })
            return try JSON(parsing: try await tool.run(input).first?.text ?? "")
        }
        let made = try await run("memory_write", ["path": "/topics/a.md", "content": "one\ntwo\nthree\n", "if_version": "new"])
        let version = try #require(made["version"].string)
        #expect(try await run("memory_write", ["path": "/topics/a.md", "content": "x", "if_version": "new"])["current_version"].string == version)
        let cut = try await run("memory_str_replace", ["path": "/topics/a.md", "old_str": "two", "new_str": "", "if_version": .string(version)])
        #expect(try store.memory("b", "/topics/a.md")?.content == "one\nthree\n")
        _ = try await run("memory_append", ["path": "/topics/a.md", "content": "four", "if_version": cut["version"]])
        #expect(try store.memory("b", "/topics/a.md")?.content == "one\nthree\nfour\n")
        #expect(try await run("memory_append", ["path": "/topics/a.md", "content": "4111 1111 1111 1111", "if_version": "x"])["error"].string?.hasPrefix("Refused") == true)
        #expect(try await run("memory_read", ["path": "/topics/a.md"])["files"][0]["content"].string == "one\nthree\nfour\n")
        #expect(try await run("memory_list", [:])["files"].array?.count == 1)
    }

    @Test func documents() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func zip(_ files: KeyValuePairs<String, String>) throws -> URL {
            let url = folder.appending(path: newID())
            let zip = try ZipWriter(url)
            for (name, text) in files { try zip.add(name, Data(text.utf8)) }
            try zip.finish()
            return url
        }
        let word = try zip(["word/document.xml": """
            <w:document xmlns:w="w"><w:body><w:p><w:pPr><w:pStyle w:val="Heading2"/></w:pPr><w:r><w:t>Title</w:t></w:r></w:p>
            <w:p><w:r><w:t xml:space="preserve">Hello </w:t></w:r><w:r><w:t>&amp; you</w:t><w:tab/><w:t>x</w:t></w:r></w:p>
            <w:p><w:pPr><w:numPr><w:ilvl w:val="1"/></w:numPr></w:pPr><w:r><w:t>Item</w:t></w:r></w:p>
            <w:tbl><w:tr><w:tc><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>B</w:t></w:r></w:p></w:tc></w:tr></w:tbl></w:body></w:document>
            """])
        let device = Device()
        #expect(try Documents.text(word, mime: Files.mime("docx"), device: device) == "## Title\n\nHello & you\tx\n\n  - Item\n\n| A | B |\n| --- | --- |")
        let slide = "<p:sld xmlns:p=\"p\" xmlns:a=\"a\"><a:p><a:r><a:t>%</a:t></a:r></a:p></p:sld>"
        let slides = try zip(["ppt/slides/slide10.xml": slide.replacing("%", with: "Ten"), "ppt/slides/slide2.xml": slide.replacing("%", with: "Two")])
        #expect(try Documents.text(slides, mime: Files.mime("pptx"), device: device) == "## Slide 1\nTwo\n\n## Slide 2\nTen")
        let book = try zip([
            "META-INF/container.xml": "<container><rootfiles><rootfile full-path=\"OPS/book.opf\"/></rootfiles></container>",
            "OPS/book.opf": "<package xmlns:dc=\"d\"><metadata><dc:title>Tale</dc:title></metadata><manifest><item id=\"a\" href=\"one.xhtml\"/></manifest><spine><itemref idref=\"a\"/></spine></package>",
            "OPS/one.xhtml": "<html><head><title>x</title></head><body><h1>One</h1><p>It <b>was</b> dark.</p></body></html>",
        ])
        #expect(try Documents.text(book, mime: Files.mime("epub"), device: device) == "# Tale\n\n# One\n\nIt was dark.")
        #expect(throws: (any Error).self) { try Documents.text(book, mime: Files.mime("docx"), device: device) }
    }

    @Test func damagedSettingsAreReported() throws {
        let folder = temporaryFolder()
        let store = try Store(folder)
        try Data("{broken".utf8).write(to: folder.appending(path: "settings.json"))
        #expect(throws: (any Error).self) { try store.loadSettings() }
    }
}

@MainActor struct MemoryTests {
    @Test func memoriesAreMadeInTheBackground() async throws {
        var settings = testSettings()
        var assistant = settings.assistant
        assistant.memory = true
        assistant.autoMemory = true
        settings.update(assistant)
        let transport = FakeTransport([
            say("Nice"),
            .json(["choices": [["message": ["content": "", "tool_calls": [[
                "id": "w", "function": ["name": "memory_write", "arguments": .string(js([
                    "path": "/profile.md", "content": "- [stated] Has a cat", "if_version": "new",
                ]).text)],
            ]]]]]]),
            .json(["choices": [["message": ["content": "Done"]]]]),
        ])
        let engine = try await testEngine(transport, settings)
        engine.memory.idle = .milliseconds(20)
        let session = engine.newChat()
        engine.send([.text("I have a cat")], in: session)
        await finish(session)
        let system = transport.requests[0].body?["messages"][0]["content"].string ?? ""
        #expect(system.contains("<memory_system>") && system.contains("<profile version=\"new\">"))
        #expect(transport.requests[0].body?["tools"].array?.contains { $0["function"]["name"].string == "memory_write" } == true)
        let bank = assistant.memoryID
        for _ in 0..<300 where engine.memory.status[bank]?.last == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(engine.memory.status[bank]?.last?.changed == ["/profile.md"])
        #expect(engine.memory.status[bank]?.last?.error == nil)
        #expect(try engine.store.memories(bank).map(\.content) == ["- [stated] Has a cat"])
        for _ in 0..<100 where engine.memory.status[bank]?.pendingTurns != 0 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(engine.memory.status[bank]?.pendingTurns == 0)
        let input = transport.requests[1].body?["messages"].array?.last?["content"].string ?? ""
        #expect(input.contains("[USER #0]: I have a cat"))
        #expect(input.contains("[ASSISTANT #1]: Nice"))
    }

    @Test func unfinishedTurnsWait() {
        var chat = Chat(assistantID: "a", nodes: [Node(.user("1")), Node(.assistant("2")), Node(.user("3"))])
        chat.updatedAt = .now
        let batch = ChatBatch(chat, after: Date(millis: 0))
        #expect(batch.count == 1)
        #expect(batch.turns.contains("#0") && !batch.turns.contains("#2"))
    }
}
