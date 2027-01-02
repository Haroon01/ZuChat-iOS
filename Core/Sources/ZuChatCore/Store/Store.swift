import Foundation
import Synchronization

/// A chat in a list, without its messages
public struct ChatSummary: Sendable, Hashable, Identifiable {
    public var id: ID
    public var assistantID: ID
    public var title: String
    public var preview: String
    public var isPinned: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var folderID: ID?
}

public struct Folder: Sendable, Hashable, Identifiable {
    public var id: ID
    public var assistantID: ID
    public var name: String
    public var order: Int
    public var createdAt: Date
}

public struct SearchResult: Sendable, Hashable, Identifiable {
    public var messageID: ID
    public var chatID: ID
    public var title: String
    /// Matches are in [brackets]
    public var snippet: String
    public var date: Date
    public var id: ID { messageID }
}

/// What a request was for, in the statistics
public enum UsageSource: String, Sendable { case chat = "CHAT", compression = "COMPRESSION", title = "TITLE", memory = "MEMORY" }

/// Chats, folders, memory and usage on disk
public final class Store: Sendable {
    public let database: Database
    public let files: Files
    let folder: URL
    /// Assistants that were deleted, for which nothing is written any more
    let refused = Mutex<Set<ID>>([])
    /// How often the user changed the memories of an assistant, and not a model
    let ownChanges = Mutex<[ID: Int]>([:])

    public init(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.folder = folder
        files = Files(folder.appending(path: "files"))
        database = try Database(folder.appending(path: "chats.db"))
        try database.script("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;")
        try database.script(Schema.sql)
        // The search index can be rebuilt, so it stays out of the database that goes into backups
        try database.run("ATTACH DATABASE ? AS search", [.text(folder.appending(path: "search.db").path)])
        try database.script("""
            CREATE VIRTUAL TABLE IF NOT EXISTS search.message USING fts5(
                text, message_id UNINDEXED, node_id UNINDEXED, chat_id UNINDEXED
            );
            """)
    }

    // MARK: Settings

    private var settingsURL: URL { folder.appending(path: "settings.json") }

    public func loadSettings() throws -> Settings {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return Settings() }
        return Settings(raw: try JSON(parsing: Data(contentsOf: settingsURL))).normalized()
    }

    public func save(_ settings: Settings) throws { try settings.raw.data.write(to: settingsURL, options: .atomic) }

    /// The list of OpenRouter as it came. It can be asked for again, so it is no part of backups.
    var modelsURL: URL { folder.appending(path: "models.json") }

    /// The files of temporary chats, so that they can go even when iOS ends the app before the chat is closed. Nothing else about such a chat is written down.
    private var leftoversURL: URL { folder.appending(path: "temporary.json") }

    func track(_ files: Set<String>) throws {
        if files.isEmpty { try? FileManager.default.removeItem(at: leftoversURL) } else { try JSONEncoder().encode(files.sorted()).write(to: leftoversURL, options: .atomic) }
    }

    func deleteLeftovers() throws {
        guard let data = try? Data(contentsOf: leftoversURL) else { return }
        try deleteUnused(Set(JSONDecoder().decode([String].self, from: data)))
        try track([])
    }

    // MARK: Chats

    private static let summary = "id, assistant_id, title, preview, is_pinned, create_at, update_at, folder_id"

    private static func summary(_ row: Database.Row) -> ChatSummary {
        ChatSummary(
            id: row.string(0), assistantID: row.string(1), title: row.string(2), preview: row.string(3),
            isPinned: row.int(4) != 0, createdAt: Date(millis: row.int(5)), updatedAt: Date(millis: row.int(6)),
            folderID: row.string(7).nonBlank
        )
    }

    public func chats(of assistantID: ID? = nil, limit: Int = -1) throws -> [ChatSummary] {
        try database.rows(
            """
            SELECT \(Self.summary) FROM ConversationEntity WHERE ?1 IS NULL OR assistant_id = ?1
            ORDER BY is_pinned DESC, update_at DESC LIMIT ?2
            """, [assistantID.sql, .int(limit)], Self.summary
        )
    }

    public func chat(_ id: ID) throws -> Chat? {
        let chats = try database.rows(
            """
            SELECT assistant_id, title, is_pinned, create_at, update_at, custom_system_prompt, folder_id, config
            FROM ConversationEntity WHERE id = ?
            """, [.text(id)]
        ) { row in
            var chat = Chat(id: id, assistantID: row.string(0), title: row.string(1), folderID: row.string(6).nonBlank)
            chat.isPinned = row.int(2) != 0
            chat.createdAt = Date(millis: row.int(3))
            chat.updatedAt = Date(millis: row.int(4))
            chat.systemPrompt = row.string(5).nonBlank
            chat.config = (try? JSON(parsing: row.string(7)))?.object.map { ChatConfig(raw: .object($0)) }
            return chat
        }
        guard var chat = chats.first else { return nil }
        chat.nodes = try nodes(of: id)
        return chat
    }

    private func nodes(of chatID: ID) throws -> [Node] {
        var nodes = try database.rows(
            "SELECT id, messages, select_index FROM message_node WHERE conversation_id = ? ORDER BY node_index", [.text(chatID)]
        ) { row -> Node? in
            let messages = [Message](json: (try? JSON(parsing: row.string(1))) ?? .null)
            return messages.isEmpty ? nil : Node(id: row.string(0), messages: messages, selected: row.int(2))
        }.compactMap { $0 }
        nodes.mergeToolMessages()
        return nodes
    }

    /// Writes the chat and those messages that differ from `old`
    public func save(_ chat: Chat, replacing old: Chat? = nil) throws {
        try database.transaction {
            guard !refuses(chat.assistantID) else { return }
            try database.run(
                """
                INSERT INTO ConversationEntity (id, assistant_id, title, nodes, create_at, update_at, is_pinned,
                    custom_system_prompt, folder_id, config, preview)
                VALUES (?, ?, ?, '[]', ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT (id) DO UPDATE SET assistant_id = excluded.assistant_id, title = excluded.title,
                    update_at = excluded.update_at, is_pinned = excluded.is_pinned,
                    custom_system_prompt = excluded.custom_system_prompt, folder_id = excluded.folder_id,
                    config = excluded.config, preview = excluded.preview
                """,
                [
                    .text(chat.id), .text(chat.assistantID), .text(chat.title), .int(chat.createdAt.millis),
                    .int(chat.updatedAt.millis), .int(chat.isPinned ? 1 : 0), .text(chat.systemPrompt ?? ""),
                    .text(chat.folderID ?? ""), .text(chat.config?.raw.text ?? ""), .text(chat.preview),
                ]
            )
            let before = Dictionary((old?.nodes ?? []).enumerated().map { ($1.id, ($0, $1)) }, uniquingKeysWith: { $1 })
            let kept = Set(chat.nodes.map(\.id))
            let removed = old == nil ? try nodeIDs(of: chat.id).filter { !kept.contains($0) } : before.keys.filter { !kept.contains($0) }
            for id in removed {
                try database.run("DELETE FROM message_node WHERE id = ?", [.text(id)])
                try database.run("DELETE FROM search.message WHERE node_id = ?", [.text(id)])
            }
            for (index, node) in chat.nodes.enumerated() {
                if let (position, same) = before[node.id], same == node {
                    if position != index {
                        try database.run("UPDATE message_node SET node_index = ? WHERE id = ?", [.int(index), .text(node.id)])
                    }
                    continue
                }
                try database.run(
                    "INSERT OR REPLACE INTO message_node (id, conversation_id, node_index, messages, select_index) VALUES (?, ?, ?, ?, ?)",
                    [.text(node.id), .text(chat.id), .int(index), .text(node.messages.json.text), .int(node.selected)]
                )
                try database.run("DELETE FROM search.message WHERE node_id = ?", [.text(node.id)])
                try addToSearch(node, in: chat.id)
            }
        }
    }

    func nodeIDs(of chatID: ID) throws -> [ID] {
        try database.rows("SELECT id FROM message_node WHERE conversation_id = ?", [.text(chatID)]) { $0.string(0) }
    }

    /// Changes one value without touching the messages
    public func set(_ chatID: ID, title: String? = nil, pinned: Bool? = nil, assistant: ID? = nil, folder: ID?? = nil) throws {
        if let title { try database.run("UPDATE ConversationEntity SET title = ? WHERE id = ?", [.text(title), .text(chatID)]) }
        if let pinned {
            try database.run("UPDATE ConversationEntity SET is_pinned = ? WHERE id = ?", [.int(pinned ? 1 : 0), .text(chatID)])
        }
        if let assistant {
            // Folders belong to an assistant
            try database.run(
                "UPDATE ConversationEntity SET assistant_id = ?, folder_id = '' WHERE id = ?", [.text(assistant), .text(chatID)]
            )
        }
        if let folder {
            try database.run("UPDATE ConversationEntity SET folder_id = ? WHERE id = ?", [.text(folder ?? ""), .text(chatID)])
        }
    }

    public func deleteChat(_ id: ID) throws {
        let files = try chat(id)?.files ?? []
        try database.transaction {
            try database.run("DELETE FROM search.message WHERE chat_id = ?", [.text(id)])
            try database.run("DELETE FROM ConversationEntity WHERE id = ?", [.text(id)])
        }
        try deleteUnused(files)
    }

    /// Deletes files no message uses any more. Versions and forks can share one.
    public func deleteUnused(_ names: Set<String>) throws {
        for name in names {
            let file = name.split(separator: "/").last.map(String.init) ?? name
            let used = try database.rows(
                "SELECT 1 FROM message_node WHERE instr(messages, ?) > 0 LIMIT 1", [.text(file)]
            ) { _ in true }
            if used.isEmpty { files.delete(name) }
        }
    }

    /// Files in the upload folder that no message mentions
    public func unusedFiles(keeping: Set<String> = []) throws -> [Files.Entry] {
        var used = keeping
        _ = try database.rows("SELECT messages FROM message_node WHERE instr(messages, '/files/upload/') > 0") { row in
            for match in row.string(0).matches(of: /\/files\/upload\/([^"\\]+)/) { used.insert(String(match.1)) }
        }
        return files.list().filter { entry in
            let file = entry.name.split(separator: "/").last.map(String.init) ?? ""
            return !used.contains(file) && !used.contains(entry.name)
        }
    }

    /// Files that only the chats of these assistants have
    public func files(onlyOf assistants: Set<ID>) throws -> Set<String> {
        var own = Set<String>(), others = Set<String>()
        _ = try database.rows(
            "SELECT n.messages, c.assistant_id FROM message_node n JOIN ConversationEntity c ON c.id = n.conversation_id WHERE instr(n.messages, '/files/upload/') > 0"
        ) { row in
            for match in row.string(0).matches(of: /\/files\/upload\/([^"\\]+)/) {
                if assistants.contains(row.string(1)) { own.insert(String(match.1)) } else { others.insert(String(match.1)) }
            }
        }
        return own.subtracting(others)
    }

    // MARK: Search

    private func addToSearch(_ node: Node, in chatID: ID) throws {
        for message in node.messages where message.role == .user || message.role == .assistant {
            let text = message.text
            if text.isBlank { continue }
            try database.run(
                "INSERT INTO search.message (text, message_id, node_id, chat_id) VALUES (?, ?, ?, ?)",
                [.text(text), .text(message.id), .text(node.id), .text(chatID)]
            )
        }
    }

    public func rebuildSearch() throws {
        let chats = try database.rows("SELECT id FROM ConversationEntity") { $0.string(0) }
        try database.transaction {
            try database.run("DELETE FROM search.message")
            for id in chats { for node in try nodes(of: id) { try addToSearch(node, in: id) } }
        }
    }

    public enum SearchOrder: Sendable, CaseIterable { case relevance, newest, oldest }

    public func search(_ query: String, order: SearchOrder = .relevance, assistants: [ID]? = nil, limit: Int = 100) throws -> [SearchResult] {
        // Every word must appear, also as the start of a longer one. Quotes keep search syntax out.
        let words = query.split { !$0.isLetter && !$0.isNumber }.map { "\"\($0)\"*" }
        guard !words.isEmpty else { return [] }
        let filter = assistants.map { ids in "AND c.assistant_id IN (\(ids.map { _ in "?" }.joined(separator: ",")))" } ?? ""
        let sort = switch order {
        case .relevance: "rank"
        case .newest: "c.update_at DESC"
        case .oldest: "c.update_at"
        }
        return try database.rows(
            """
            SELECT s.message_id, c.id, c.title, snippet(message, 0, '[', ']', '…', 24), c.update_at
            FROM search.message s JOIN ConversationEntity c ON c.id = s.chat_id
            WHERE message MATCH ? \(filter) ORDER BY \(sort) LIMIT ?
            """, [.text(words.joined(separator: " "))] + (assistants ?? []).map(SQLValue.text) + [.int(limit)]
        ) {
            SearchResult(messageID: $0.string(0), chatID: $0.string(1), title: $0.string(2), snippet: $0.string(3),
                         date: Date(millis: $0.int(4)))
        }
    }

    /// The best message of every chat that has all the words
    public func searchChats(_ query: String, assistants: [ID]? = nil) throws -> [ID: SearchResult] {
        var found: [ID: SearchResult] = [:]
        for result in try search(query, assistants: assistants, limit: 5000) where found[result.chatID] == nil { found[result.chatID] = result }
        return found
    }

    // MARK: Folders

    public func folders(of assistantID: ID) throws -> [Folder] {
        try database.rows(
            "SELECT id, name, sort_index, create_at FROM conversation_folder WHERE assistant_id = ? ORDER BY sort_index, create_at",
            [.text(assistantID)]
        ) { Folder(id: $0.string(0), assistantID: assistantID, name: $0.string(1), order: $0.int(2), createdAt: Date(millis: $0.int(3))) }
    }

    @discardableResult
    public func addFolder(_ name: String, to assistantID: ID) throws -> Folder {
        let order = (try folders(of: assistantID).map(\.order).max() ?? -1) + 1
        let folder = Folder(id: newID(), assistantID: assistantID, name: name, order: order, createdAt: .now)
        try save(folder)
        return folder
    }

    public func save(_ folder: Folder) throws {
        guard !refuses(folder.assistantID) else { return }
        try database.run(
            "INSERT OR REPLACE INTO conversation_folder (id, assistant_id, name, sort_index, create_at) VALUES (?, ?, ?, ?, ?)",
            [.text(folder.id), .text(folder.assistantID), .text(folder.name), .int(folder.order), .int(folder.createdAt.millis)]
        )
    }

    /// Its chats stay, outside any folder
    public func deleteFolder(_ id: ID) throws {
        try database.transaction {
            try database.run("UPDATE ConversationEntity SET folder_id = '' WHERE folder_id = ?", [.text(id)])
            try database.run("DELETE FROM conversation_folder WHERE id = ?", [.text(id)])
        }
    }

}

extension [Node] {
    /// Very old chats kept tool results in messages of their own; they belong to the reply that asked for them
    mutating func mergeToolMessages() {
        guard contains(where: { $0.message.role == .tool }) else { return }
        var result: [Node] = []
        for node in self {
            guard let last = result.last else {
                if node.message.role != .tool { result.append(node) }
                continue
            }
            var message = last.message
            if node.message.role == .tool {
                for tool in node.message.tools {
                    if message.tools.contains(where: { $0.id == tool.id }) {
                        message.updateTool(tool.id) { $0.output = tool.output }
                    }
                }
            } else if node.message.role == .assistant, message.role == .assistant,
                      message.tools.contains(where: \.isExecuted) {
                message.parts += node.message.parts
                message.usage = [message.usage, node.message.usage].compactMap { $0 }.reduce(nil) { ($0 ?? Usage()) + $1 }
                message.lastUsage = node.message.lastUsage ?? node.message.usage
                message.finishedAt = node.message.finishedAt
            } else {
                result.append(node)
                continue
            }
            result[result.count - 1].messages[last.selected] = message
        }
        self = result
    }
}
