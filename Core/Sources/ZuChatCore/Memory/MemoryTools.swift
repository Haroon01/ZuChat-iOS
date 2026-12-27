import Foundation

enum MemoryTools {
    static let writes = ["memory_write", "memory_str_replace", "memory_append", "memory_delete"]

    static func build(_ store: Store, bank: ID, canDelete: Bool = true) -> [Tool] {
        let version = JSON.field("string", "The version returned by the most recent read or write of this file")
        let path = JSON.field("string", "Path of the file")
        var tools = [
            Tool(
                name: "memory_read",
                description: "Read one or more memory files. Returns each file's content and version.",
                schema: .input([
                    "path": .field("array", "Paths of the files to read, e.g. [\"/topics/food.md\"]", items: ["type": "string"]),
                ], required: ["path"])
            ) { input in
                // Some models send a plain string for a single file
                let paths = (input["path"].array ?? [input["path"]]).compactMap(\.string).prefix(20)
                guard !paths.isEmpty else { throw APIError("path is required") }
                let files = try paths.map { ($0, try store.memory(bank, $0)) }
                var result: [String: JSON] = ["files": .array(files.compactMap(\.1).map {
                    ["path": .string($0.path), "version": .string($0.version), "content": .string($0.content)]
                })]
                let missing = files.filter { $0.1 == nil }.map { JSON.string($0.0) }
                if !missing.isEmpty { result["not_found"] = .array(missing) }
                return .result(.object(result))
            },
            Tool(
                name: "memory_write",
                description: """
                    Create a memory file or overwrite it entirely. content is the complete file; lines not included are removed.
                    if_version: pass "new" for a new file, or the version returned by the most recent read or write of an existing file.
                    """,
                schema: .input([
                    "path": .field("string", "Path of the file, e.g. /topics/food.md"),
                    "content": .field("string", "The complete file content"),
                    "if_version": .field("string", "\"new\" for a new file, otherwise the file's current version"),
                ], required: ["path", "content", "if_version"])
            ) { input in
                let (path, content) = (try input.required("path"), try input.required("content"))
                return try guarded(path, content) {
                    try store.writeMemory(bank, path, content, version: input.required("if_version"))
                }
            },
            Tool(
                name: "memory_str_replace",
                description: """
                    Replace the single occurrence of old_str in a memory file with new_str. An empty new_str deletes it.
                    Rejected when old_str matches zero or several places.
                    """,
                schema: .input([
                    "path": path, "old_str": .field("string", "Text to replace; must match exactly one place"),
                    "new_str": .field("string", "Replacement text; empty to delete"), "if_version": version,
                ], required: ["path", "old_str", "new_str", "if_version"])
            ) { input in
                let (path, new) = (try input.required("path"), try input.required("new_str"))
                return try guarded(path, new) {
                    try store.replaceInMemory(bank, path, input.required("old_str"), new, version: input.required("if_version"))
                }
            },
            Tool(
                name: "memory_append",
                description: "Append one line to the end of a memory file.",
                schema: .input(["path": path, "content": .field("string", "The line to append"), "if_version": version],
                               required: ["path", "content", "if_version"])
            ) { input in
                let (path, content) = (try input.required("path"), try input.required("content"))
                guard !content.isBlank else { throw APIError("content must not be blank") }
                return try guarded(path, content) {
                    try store.appendToMemory(bank, path, content, version: input.required("if_version"))
                }
            },
        ]
        if canDelete {
            tools.append(Tool(
                name: "memory_delete",
                description: "Delete an entire memory file. Only use when the user explicitly asks to forget a whole topic.",
                schema: .input(["path": path, "if_version": version], required: ["path", "if_version"])
            ) { input in
                let path = try input.required("path")
                return output(try store.deleteMemory(bank, path, version: input.required("if_version")), path)
            })
        }
        tools.append(Tool(
            name: "memory_list",
            description: "List memory files (path, size, update time), optionally filtered by path prefix.",
            schema: .input(["path_prefix": .field("string", "Only list files whose path starts with this, e.g. /people/")])
        ) { input in
            let files = try store.memories(bank).filter { $0.path.hasPrefix(input["path_prefix"].string ?? "") }
            return .result(["files": .array(files.map {
                ["path": .string($0.path), "size": .int($0.content.utf8.count), "updated_at": .string(DateText.moment($0.updatedAt))]
            })])
        })
        return tools
    }

    private static func guarded(_ path: String, _ content: String, _ write: () throws -> MemoryWrite) rethrows -> [Part] {
        if let found = ForbiddenContent.find(in: content) {
            return output(.refused(
                "Refused: the content looks like it contains \(found), which is never stored in memory. "
                    + "Leave it out, and tell the user in one sentence that it cannot be saved."
            ), path)
        }
        return output(try write(), path)
    }

    private static func output(_ result: MemoryWrite, _ path: String) -> [Part] {
        switch result {
        case .saved(let file?): .result(["path": .string(file.path), "version": .string(file.version)])
        case .saved(nil): .result(["path": .string(path), "deleted": true])
        case .refused(let reason): .result(["error": .string(reason)])
        case .conflict(nil):
            .result(["error": .string("\(path) does not exist. Create it with memory_write and if_version=\"new\".")])
        case .conflict(let file?):
            .result([
                "error": .string("Version conflict: \(path) already exists or has changed since you read it. "
                    + "Merge your change into current_content and retry with current_version."),
                "current_version": .string(file.version), "current_content": .string(file.content),
            ])
        }
    }

    // MARK: Earlier chats

    static func recentChats(_ store: Store, _ assistantID: ID) -> Tool {
        Tool(
            name: "recent_chats",
            description: """
                List the user's recent conversations with you to understand their preferences and ongoing topics.
                Returns conversation titles and the date of last activity, ordered by pinned first then most recently updated.
                Use this when you need quick context about what the user has been discussing lately.
                Only titles and dates are returned; use `conversation_search` to look up the actual content.
                """,
            schema: .input(["limit": .field("integer", "Maximum number of recent conversations to return (default: 10, max: 30)")])
        ) { input in
            let chats = try store.chats(of: assistantID, limit: min(max(input["limit"].int ?? 10, 1), 30))
            return .result(.array(chats.map {
                ["id": .string($0.id), "title": .string($0.title.nonBlank ?? "Untitled"), "last_chat": day($0.updatedAt)]
            }))
        }
    }

    static func search(_ store: Store, _ assistantIDs: [ID]) -> Tool {
        Tool(
            name: "conversation_search",
            description: """
                Full-text search across the user's past conversations to recall specific information they mentioned before.
                Use focused keywords. Run multiple searches with different keywords if needed.
                Each result includes the conversation title, a snippet with matched keywords wrapped in [brackets], and the date.
                """,
            schema: .input([
                "query": .field("string", "Keywords to search for in past conversation messages"),
                "limit": .field("integer", "Maximum number of results to return (default: 15, max: 50)"),
            ], required: ["query"])
        ) { input in
            let limit = min(max(input["limit"].int ?? 15, 1), 50)
            return .result(.array(try store.search(input.required("query"), assistants: assistantIDs, limit: limit).map {
                ["conversation_id": .string($0.chatID), "title": .string($0.title.nonBlank ?? "Untitled"),
                 "snippet": .string($0.snippet), "date": day($0.date)]
            }))
        }
    }

    static func read(_ store: Store, _ assistantIDs: [ID]) -> Tool {
        Tool(
            name: "conversation_read",
            description: """
                Read the messages of one conversation in full, by position.
                Use it when a message you were given was cut off, or a search snippet needs its surrounding context.
                Positions are the #numbers shown next to each message.
                """,
            schema: .input([
                "conversation_id": .field("string", "Id of the conversation"),
                "offset": .field("integer", "Position of the first message to return (default: 0)"),
                "limit": .field("integer", "Maximum number of messages to return (default: 20, max: 40)"),
            ], required: ["conversation_id"])
        ) { input in
            guard let chat = try store.chat(input.required("conversation_id")), assistantIDs.contains(chat.assistantID) else {
                throw APIError("conversation not found")
            }
            let messages = chat.dialogue
            let start = min(max(input["offset"].int ?? 0, 0), messages.count)
            let limit = min(max(input["limit"].int ?? 20, 1), 40)
            return .result([
                "title": .string(chat.title.nonBlank ?? "Untitled"), "total": .int(messages.count),
                "messages": .array(messages[start...].prefix(limit).enumerated().map { index, message in
                    ["position": .int(start + index), "role": .string(message.role.rawValue.uppercased()),
                     "date": day(message.createdAt), "text": .string(String(message.text.prefix(12000)))]
                }),
            ])
        }
    }

    static func day(_ date: Date) -> JSON { .string(String(DateText.local(date).prefix(10))) }
}

extension ToolCall {
    /// The memory file this call changed; nil for other tools and refused writes
    var changedMemory: String? {
        guard MemoryTools.writes.contains(name), isExecuted, let result = try? JSON(parsing: outputText),
              result["error"].isNull, let path = result["path"].string else { return nil }
        return MemoryFile.normalize(path) ?? path
    }
}
