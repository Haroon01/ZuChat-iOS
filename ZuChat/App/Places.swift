import Foundation
import ZuChatCore

/// A message in a chat, and how far its top is below the bar. Above it when that is less than 0.
struct Place: Codable, Equatable {
    var row: ID
    var offset: Double

    /// Where a message is that the chat opens at
    static func top(of row: ID) -> Place { Place(row: row, offset: 16) }
}

/// Where chats open, by their ids. Nothing of what is in them.
struct Places: Codable, Equatable {
    /// Where a chat was being read. Those that were at their end are not here.
    var read: [ID: Place] = [:]
    /// The reply that came while another chat was open
    var unread: [ID: ID] = [:]

    private static var url: URL { Launch.folder.appending(path: CommandLine.arguments.contains("--demo") ? "demo-places.json" : "places.json") }

    static func load() -> Places {
        #if DEBUG
        if CommandLine.arguments.contains("--demo"), !CommandLine.arguments.contains("--keep") { try? FileManager.default.removeItem(at: url) }
        #endif
        return (try? JSONDecoder().decode(Places.self, from: Data(contentsOf: url))) ?? Places()
    }

    func save() {
        try? FileManager.default.createDirectory(at: Launch.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
    }
}
