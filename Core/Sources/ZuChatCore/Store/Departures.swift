import Foundation

/// An assistant that the user deleted, as long as its chats, files and memories are not all gone.
/// It is written down, so that the work is finished at the next launch if the app was ended in the middle.
public struct Departure: Codable, Sendable, Equatable {
    /// To bring it back should the work fail
    var assistant: JSON
    /// Where it stood among the others
    var index: Int
    /// The files of its chats. Once a chat is gone, nothing else knows them.
    var files: Set<String> = []
    var id: ID { assistant["id"].string ?? "" }
}

extension Store {
    private var departuresURL: URL { folder.appending(path: "leaving.json") }

    public func departures() throws -> [Departure] {
        guard let data = try? Data(contentsOf: departuresURL) else { return [] }
        return try JSONDecoder().decode([Departure].self, from: data)
    }

    func write(_ departures: [Departure]) throws {
        if departures.isEmpty { try? FileManager.default.removeItem(at: departuresURL) } else { try JSONEncoder().encode(departures).write(to: departuresURL, options: .atomic) }
    }

    /// Replies and memories that were under way when their assistant was deleted must not bring any of it back
    func refuse(_ assistant: ID) { _ = refused.withLock { $0.insert(assistant) } }
    func accept(_ assistant: ID) { _ = refused.withLock { $0.remove(assistant) } }
    /// After a restored backup, which can hold any assistant again
    func refuse(only assistants: Set<ID>) { refused.withLock { $0 = assistants } }
    func refuses(_ assistant: ID) -> Bool { refused.withLock { $0.contains(assistant) } }

    /// Deletes everything an assistant has, and returns its chats. In small steps with room between them, as all others who need the database wait meanwhile.
    /// Doing it again after only a part was done is fine.
    func deleteData(of id: ID, files known: Set<String>, pause: Duration, note: @Sendable (Set<String>) async throws -> Void) async throws -> [ID] {
        let ids = try database.rows("SELECT id FROM ConversationEntity WHERE assistant_id = ?", [.text(id)]) { $0.string(0) }
        var names = known
        for chat in ids {
            names.formUnion(try files(in: chat))
            try await breathe()
        }
        if names != known { try await note(names) }
        do {
            // The index cannot be asked by chat, so it is read once for all of them
            let chats = Set(ids)
            var entries: [ID: [Int]] = [:], last = 0
            while !chats.isEmpty {
                let some = try database.rows("SELECT rowid, chat_id FROM search.message WHERE rowid > ? ORDER BY rowid LIMIT 300", [.int(last)]) { ($0.int(0), $0.string(1)) }
                guard let end = some.last?.0 else { break }
                for (row, chat) in some where chats.contains(chat) { entries[chat, default: []].append(row) }
                last = end
                try await breathe()
            }
            for chat in ids {
                if pause > .zero { try await Task.sleep(for: pause) }
                // The messages of a long chat go a few at a time, its own row last, so that a chat cut short is found again
                let rows = entries[chat] ?? []
                for start in stride(from: 0, to: rows.count, by: 100) {
                    try database.transaction { for row in rows[start..<min(start + 100, rows.count)] { try database.run("DELETE FROM search.message WHERE rowid = ?", [.int(row)]) } }
                    try await breathe()
                }
                let nodes = try nodeIDs(of: chat).dropLast(100)
                for start in stride(from: 0, to: nodes.count, by: 100) {
                    try database.transaction { for node in nodes[start..<min(start + 100, nodes.count)] { try database.run("DELETE FROM message_node WHERE id = ?", [.text(node)]) } }
                    try await breathe()
                }
                // Takes the messages that are left with it
                try database.run("DELETE FROM ConversationEntity WHERE id = ?", [.text(chat)])
                try await breathe()
            }
            try database.run("DELETE FROM conversation_folder WHERE assistant_id = ?", [.text(id)])
            try database.run("DELETE FROM memory_file WHERE assistant_id = ?", [.text(id)])
        } catch {
            if !(error is CancellationError) { try? await sweep(names) }
            throw error
        }
        try await sweep(names)
        return ids
    }

    /// The lock of the database goes to whoever asks first, which would be this work again and again
    private func breathe() async throws { try await Task.sleep(for: .milliseconds(1)) }

    private func files(in chat: ID) throws -> Set<String> {
        let texts = try database.rows("SELECT messages FROM message_node WHERE conversation_id = ? AND instr(messages, '/files/') > 0", [.text(chat)]) { $0.string(0) }
        return Set(texts.flatMap { text in [Message](json: (try? JSON(parsing: text)) ?? .null).flatMap { $0.parts.flatMap(\.files) } })
    }

    /// Deletes those of the files that no message has any more, as `deleteUnused` does, but reads all messages only once
    private func sweep(_ names: Set<String>) async throws {
        guard !names.isEmpty else { return }
        func file(_ name: String) -> String { name.split(separator: "/").last.map(String.init) ?? name }
        var left = Dictionary(grouping: names, by: file), last = 0
        while !left.isEmpty {
            let some = try database.rows(
                "SELECT rowid, CASE WHEN instr(messages, '/files/') > 0 THEN messages END FROM message_node WHERE rowid > ? ORDER BY rowid LIMIT 100", [.int(last)]
            ) { ($0.int(0), $0.text(1)) }
            guard let end = some.last?.0 else { break }
            for text in some.compactMap(\.1) { for match in text.matches(of: /\/files\/[^\/"\\]+\/([^"\\]+)/) { left[String(match.1)] = nil } }
            last = end
            try await breathe()
        }
        for name in left.values.joined() { files.delete(name) }
    }

    /// Assistants that are being deleted or just were, for a backup that is made meanwhile
    func leaving() -> (ids: Set<ID>, files: Set<String>) {
        let noted = (try? departures()) ?? []
        return (refused.withLock { $0 }.union(noted.map(\.id)), Set(noted.flatMap(\.files)))
    }
}
