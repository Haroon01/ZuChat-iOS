import Foundation

/// Backups as one zip file, in the format of the Android app
extension Store {
    public struct BackupContents: Sendable {
        public var chats: Bool
        public var files: Bool
        public init(chats: Bool = true, files: Bool = true) {
            self.chats = chats
            self.files = files
        }
    }

    private static let databaseName = "rikka_hub.db"
    private static let logName = "rikka_hub-wal"
    private static let launchCount = "launchCount"

    public func createBackup(_ contents: BackupContents, settings: Settings, launches: Int) throws -> URL {
        let stamp = DateText.local(.now).prefix(19).replacing("-", with: "").replacing(":", with: "").replacing("T", with: "_")
        let work = FileManager.default.temporaryDirectory.appending(path: newID())
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let archive = work.appending(path: "backup_\(stamp).zip")
        let zip = try ZipWriter(archive)
        // Settled only once the chats are copied: an assistant may be deleted in this moment, and none may come back without its chats
        var gone = leaving()
        if contents.chats {
            let copy = work.appending(path: "chats.db")
            database.releaseStatements()
            try database.run("VACUUM main INTO ?", [.text(copy.path)])
            gone = leaving()
            gone.files = try leaveOut(gone.ids, and: gone.files, from: copy)
            try zip.add(Self.databaseName, Data(contentsOf: copy, options: .alwaysMapped))
            try? FileManager.default.removeItem(at: copy)
        }
        var whole = settings
        whole.assistants.removeAll { gone.ids.contains($0.id) }
        var raw = whole.raw
        raw.set(Self.launchCount, .int(launches))
        try zip.add("settings.json", raw.data)
        if contents.files {
            for folder in ["upload", "fonts"] {
                for entry in files.list(folder) where !gone.files.contains(entry.url.lastPathComponent) {
                    try zip.add("\(folder)/\(entry.url.lastPathComponent)", Data(contentsOf: entry.url, options: .alwaysMapped))
                }
            }
        }
        try zip.finish()
        return archive
    }

    /// Takes assistants out of a copy of the chats, and returns the files that only they had
    private func leaveOut(_ assistants: Set<ID>, and noted: Set<String>, from url: URL) throws -> Set<String> {
        guard !assistants.isEmpty else { return [] }
        let copy = try Database(url)
        func names(_ text: String) -> [String] { text.matches(of: /\/files\/[^\/"\\]+\/([^"\\]+)/).map { String($0.1) } }
        func all() throws -> Set<String> { Set(try copy.rows("SELECT messages FROM message_node WHERE instr(messages, '/files/') > 0") { names($0.string(0)) }.joined()) }
        let before = try all().union(noted.flatMap(names))
        try copy.script("PRAGMA foreign_keys = ON;")
        for id in assistants {
            for (table, column) in [("ConversationEntity", "assistant_id"), ("conversation_folder", "assistant_id"), ("memory_file", "assistant_id")] {
                try copy.run("DELETE FROM \(table) WHERE \(column) = ?", [.text(id)])
            }
        }
        return before.subtracting(try all())
    }

    public struct Restored: Sendable {
        public var settings: Settings?
        public var launches: Int?
        public var chats = 0
        public var messages = 0
        public var files = 0
    }

    /// Replaces what is on this device with a backup. Everything is unpacked and checked first, so a damaged file
    /// changes nothing.
    public func restore(_ archive: URL, _ contents: BackupContents, keeping current: Settings) throws -> Restored {
        let zip = try ZipReader(archive)
        let manager = FileManager.default
        // On the same volume as the app's files, so finished folders can be moved into place
        let work = files.root.deletingLastPathComponent().appending(path: "restore-\(newID())")
        defer { try? manager.removeItem(at: work) }
        var result = Restored()

        if let data = try zip.read("settings.json") {
            var raw = try JSON(parsing: data)
            guard raw["assistants"].array != nil || raw["providers"].array != nil else {
                throw APIError("The settings in this backup cannot be read")
            }
            result.launches = raw[Self.launchCount].int
            raw.set(Self.launchCount, nil)
            // The look of the glass, which only this app has, stays when the backup comes from Android
            if raw["iosPalette"].isNull, !current.raw["iosPalette"].isNull { raw.set("iosPalette", current.raw["iosPalette"]) }
            var restored = Settings(raw: raw).normalized()
            // So does the private keyboard, which would otherwise be off without a word
            let key = "iosPrivateKeyboard"
            if restored.display.raw[key].isNull, current.display.privateKeyboard { restored.display.privateKeyboard = true }
            for i in restored.assistants.indices where restored.assistants[i].raw[key].isNull {
                let id = restored.assistants[i].id
                if current.assistants.contains(where: { $0.id == id && $0.privateKeyboard }) { restored.assistants[i].privateKeyboard = true }
            }
            result.settings = restored
        }

        var source: Database?
        if contents.chats, let entry = zip.entries.first(where: { $0.name == Self.databaseName }) {
            let copy = work.appending(path: "import.db")
            try zip.extract(entry, to: copy)
            if let log = zip.entries.first(where: { $0.name == Self.logName }) {
                try zip.extract(log, to: work.appending(path: "import.db-wal"))
            }
            let opened = try Database(copy)
            try opened.script("PRAGMA wal_checkpoint(TRUNCATE); PRAGMA journal_mode = DELETE;")
            guard try !opened.columns(of: "ConversationEntity").isEmpty else { throw APIError("This backup holds no chats") }
            // Table by table: a check of the whole file also opens Android's search index, whose tokenizer does not exist here
            for table in Schema.tables + ["MemoryEntity"] where try !opened.columns(of: table).isEmpty {
                guard try opened.rows("PRAGMA integrity_check(`\(table)`)", [], { $0.string(0) }) == ["ok"] else {
                    throw APIError("The chats in this backup are damaged")
                }
            }
            source = opened
        }

        if contents.files {
            for entry in zip.entries where !entry.name.hasSuffix("/") {
                let parts = entry.name.split(separator: "/").map(String.init)
                guard parts.count >= 2, Files.folders.contains(parts[0]) else { continue }
                guard !parts.contains(".."), parts.count == 2 || parts[0] == "skills" else {
                    throw APIError("This backup holds a file outside its folder: \(entry.name)")
                }
                try zip.extract(entry, to: work.appending(path: "files").appending(path: entry.name))
                result.files += 1
            }
        }
        guard result.settings != nil || source != nil || result.files > 0 else { throw APIError("No data was found in this backup") }

        if let source {
            try replaceTables(from: source.url)
            result.chats = try count("ConversationEntity")
            result.messages = try count("message_node")
        }
        if result.files > 0 {
            for folder in Files.folders {
                let new = work.appending(path: "files/\(folder)")
                guard manager.fileExists(atPath: new.path) else { continue }
                let old = files.root.appending(path: folder)
                if manager.fileExists(atPath: old.path) {
                    try manager.moveItem(at: old, to: work.appending(path: "old-\(folder)"))
                }
                try manager.moveItem(at: new, to: old)
            }
        }
        if let settings = result.settings {
            // What the backup brought back must not be deleted at the next launch
            let back = Set(settings.assistants.map(\.id))
            try write(departures().filter { !back.contains($0.id) })
            try save(settings)
        }
        return result
    }

    public func count(_ table: String) throws -> Int {
        try database.rows("SELECT COUNT(*) FROM \(table)") { $0.int(0) }.first ?? 0
    }

    /// Copies the columns both sides have, so backups from older and newer versions work
    private func replaceTables(from url: URL) throws {
        database.releaseStatements()
        try database.run("ATTACH DATABASE ? AS source", [.text(url.path)])
        defer {
            database.releaseStatements()
            try? database.run("DETACH DATABASE source")
        }
        try database.transaction {
            for table in Schema.tables.reversed() { try database.run("DELETE FROM main.\(table)") }
            for table in Schema.tables {
                let theirs = Set(try database.columns(of: table, in: "source"))
                let shared = try database.columns(of: table).filter(theirs.contains).map { "`\($0)`" }.joined(separator: ", ")
                guard !shared.isEmpty else { continue }
                let orphans = ["message_node", "memory_consolidation"].contains(table)
                    ? " WHERE conversation_id IN (SELECT id FROM main.ConversationEntity)" : ""
                try database.run("INSERT OR REPLACE INTO main.\(table) (\(shared)) SELECT \(shared) FROM source.\(table)\(orphans)")
            }
            try importOldForms()
        }
        try rebuildSearch()
    }

    /// What versions before the current one kept elsewhere
    private func importOldForms() throws {
        // Messages used to be in the chat's own row
        let inline = try database.rows(
            """
            SELECT id, nodes FROM ConversationEntity c WHERE nodes NOT IN ('', '[]')
                AND NOT EXISTS (SELECT 1 FROM message_node WHERE conversation_id = c.id)
            """
        ) { ($0.string(0), $0.string(1)) }
        for (chatID, text) in inline {
            for (index, node) in ((try? JSON(parsing: text))?.array ?? []).enumerated() where node["messages"].array?.isEmpty == false {
                try database.run(
                    "INSERT OR REPLACE INTO message_node (id, conversation_id, node_index, messages, select_index) VALUES (?, ?, ?, ?, ?)",
                    [.text(node["id"].string ?? newID()), .text(chatID), .int(index), .text(node["messages"].text),
                     .int(node["selectIndex"].int ?? 0)]
                )
            }
        }
        // Memories used to be single lines; they were always sent in full, as the profile is now
        if try !database.columns(of: "MemoryEntity", in: "source").isEmpty {
            let rows = try database.rows("SELECT assistant_id, content FROM source.MemoryEntity ORDER BY id") { ($0.string(0), $0.string(1)) }
            for (bank, memories) in Dictionary(grouping: rows, by: \.0) {
                let lines = memories.map { $0.1.split(whereSeparator: \.isNewline).map(\.trimmed).joined(separator: " ") }.filter { !$0.isBlank }
                guard !lines.isEmpty, try memory(bank, MemoryFile.profile) == nil else { continue }
                let text = "---\nname: profile\ndescription: Who the user is\n---\n\n"
                    + lines.map { "- [stated] \($0)\n" }.joined()
                try writeMemory(bank, MemoryFile.profile, text)
            }
        }
        let needsUsage = try database.columns(of: "usage_record", in: "source").isEmpty
        let needsPreview = try !database.columns(of: "ConversationEntity", in: "source").contains("preview")
        guard needsUsage || needsPreview else { return }
        for summary in try chats() {
            guard let chat = try chat(summary.id) else { continue }
            if needsPreview {
                try database.run("UPDATE ConversationEntity SET preview = ? WHERE id = ?", [.text(chat.preview), .text(chat.id)])
            }
            guard needsUsage else { continue }
            for message in chat.nodes.flatMap(\.messages) {
                guard let usage = message.usage else { continue }
                try record(usage, for: .chat, at: message.createdAt, modelID: message.modelID, modelName: message.modelSlug,
                           assistantID: chat.assistantID, chatID: chat.id)
            }
        }
    }
}
