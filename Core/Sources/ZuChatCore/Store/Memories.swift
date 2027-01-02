import Foundation

public enum MemoryWrite: Sendable, Equatable {
    /// nil when deleted
    case saved(MemoryFile?)
    /// Someone else changed it first; nil when it does not exist
    case conflict(MemoryFile?)
    case refused(String)
}

extension Store {
    static let newVersion = "new"

    public func memories(_ bank: ID) throws -> [MemoryFile] {
        try database.rows(
            "SELECT path, content, updated_at FROM memory_file WHERE assistant_id = ? ORDER BY path", [.text(bank)]
        ) { MemoryFile(path: $0.string(0), content: $0.string(1), updatedAt: Date(millis: $0.int(2))) }
    }

    public func memory(_ bank: ID, _ path: String) throws -> MemoryFile? {
        guard let path = MemoryFile.normalize(path) else { return nil }
        return try memories(bank).first { $0.path == path }
    }

    @discardableResult
    public func writeMemory(_ bank: ID, _ path: String, _ content: String, version: String? = nil) throws -> MemoryWrite {
        try changeMemory(bank, path, version, creates: true) { _ in .success(content) }
    }

    func replaceInMemory(_ bank: ID, _ path: String, _ old: String, _ new: String, version: String) throws -> MemoryWrite {
        try changeMemory(bank, path, version) { text in
            guard !old.isEmpty else { return .failure(.init("old_str must not be empty.")) }
            let places = text.ranges(of: old)
            guard let place = places.first else { return .failure(.init("old_str was not found in \(path).")) }
            guard places.count == 1 else {
                return .failure(.init("old_str matches more than one place in \(path); include more surrounding text to make it unique."))
            }
            var (start, end) = (place.lowerBound, place.upperBound)
            // Deleting a whole line takes its line break too
            if new.isEmpty, start == text.startIndex || text[text.index(before: start)] == "\n",
               end == text.endIndex || text[end] == "\n" {
                if end < text.endIndex { end = text.index(after: end) }
                else if start > text.startIndex { start = text.index(before: start) }
            }
            return .success(text.replacingCharacters(in: start..<end, with: new))
        }
    }

    func appendToMemory(_ bank: ID, _ path: String, _ line: String, version: String) throws -> MemoryWrite {
        try changeMemory(bank, path, version) { text in
            .success(text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + line.trimmingCharacters(in: .newlines) + "\n")
        }
    }

    @discardableResult
    public func deleteMemory(_ bank: ID, _ path: String, version: String? = nil) throws -> MemoryWrite {
        guard let normal = MemoryFile.normalize(path) else { return Self.invalid(path) }
        return try database.transaction {
            let current = try memory(bank, normal)
            if version == nil { noteOwnChange(bank) }
            guard let current, version == nil || version == current.version else { return .conflict(current) }
            try database.run("DELETE FROM memory_file WHERE assistant_id = ? AND path = ?", [.text(bank), .text(normal)])
            return .saved(nil)
        }
    }

    public func copyMemories(from: ID, to: ID) throws {
        for file in try memories(from) { try writeMemory(to, file.path, file.content) }
    }

    /// Models always say which version they change
    private func noteOwnChange(_ bank: ID) { ownChanges.withLock { $0[bank, default: 0] += 1 } }

    private static func invalid(_ path: String) -> MemoryWrite {
        .refused("Invalid path \"\(path)\". Use an absolute path ending in .md, e.g. /topics/food.md.")
    }

    private func changeMemory(
        _ bank: ID, _ path: String, _ version: String?, creates: Bool = false, _ change: (String) -> Result<String, APIError>
    ) throws -> MemoryWrite {
        guard let normal = MemoryFile.normalize(path) else { return Self.invalid(path) }
        return try database.transaction {
            guard !refuses(bank) else { return .refused("The assistant was deleted.") }
            if version == nil { noteOwnChange(bank) }
            let current = try memory(bank, normal)
            let matches = switch version {
            case nil: current != nil || creates
            case Self.newVersion: current == nil && creates
            default: current?.version == version
            }
            guard matches else { return .conflict(current) }
            let content: String
            switch change(current?.content ?? "") {
            case .success(let text): content = text
            case .failure(let error): return .refused(error.message)
            }
            let size = content.utf8.count
            if size > MemoryFile.maxBytes, size > current?.content.utf8.count ?? 0 {
                return .refused(
                    "\(normal) would exceed the \(MemoryFile.maxBytes / 1024)KB limit. "
                        + "Merge duplicates and drop outdated details instead of adding more."
                )
            }
            let file = MemoryFile(path: normal, content: content)
            try database.run(
                "INSERT OR REPLACE INTO memory_file (assistant_id, path, content, updated_at) VALUES (?, ?, ?, ?)",
                [.text(bank), .text(normal), .text(content), .int(file.updatedAt.millis)]
            )
            return .saved(file)
        }
    }

    // MARK: How far the background memory has read

    func consolidated(_ chatID: ID) throws -> Date? {
        try database.rows("SELECT consolidated_at FROM memory_consolidation WHERE conversation_id = ?", [.text(chatID)]) {
            Date(millis: $0.int(0))
        }.first
    }

    func setConsolidated(_ chatID: ID, _ date: Date) throws {
        try database.run(
            "INSERT OR REPLACE INTO memory_consolidation (conversation_id, consolidated_at) SELECT id, ? FROM ConversationEntity WHERE id = ?",
            [.int(date.millis), .text(chatID)]
        )
    }

    /// Chats changed since they were last read
    func unconsolidated(_ assistantIDs: [ID], since: Date, limit: Int) throws -> [ID] {
        try database.rows(
            """
            SELECT c.id FROM ConversationEntity c LEFT JOIN memory_consolidation m ON m.conversation_id = c.id
            WHERE c.update_at > ? AND (m.consolidated_at IS NULL OR c.update_at > m.consolidated_at)
                AND c.assistant_id IN (\(assistantIDs.map { _ in "?" }.joined(separator: ",")))
            ORDER BY c.update_at DESC LIMIT ?
            """, [.int(since.millis)] + assistantIDs.map(SQLValue.text) + [.int(limit)]
        ) { $0.string(0) }
    }
}
