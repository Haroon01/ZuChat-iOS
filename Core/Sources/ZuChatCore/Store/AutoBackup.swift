import Foundation

/// Backups that the app makes by itself, into a folder that the user chose. Belongs to this device and is never in a backup.
public struct AutoBackup: Codable, Equatable, Sendable {
    public enum Interval: String, Codable, CaseIterable, Sendable {
        case halfDay, day, week, month

        func next(after date: Date) -> Date {
            switch self {
            case .halfDay: date.addingTimeInterval(12 * 3600)
            case .day: date.addingTimeInterval(24 * 3600)
            case .week: date.addingTimeInterval(7 * 24 * 3600)
            case .month: Calendar.current.date(byAdding: .month, value: 1, to: date) ?? date.addingTimeInterval(30 * 24 * 3600)
            }
        }
    }

    public var isOn = false
    public var interval = Interval.day
    public var includesFiles = true
    /// Only the newest are kept
    public var isRolling = false
    public var keeps = 10
    /// How iOS finds the folder again
    public var folder: Data?
    public var folderName: String?
    public var last: Date?
    /// The size of the last one, in bytes
    public var size: Int?
    /// Why the last attempt failed
    public var problem: String?
    /// The names of those that the app made in this folder, the oldest first. Nothing else is ever deleted.
    public private(set) var made: [String] = []

    public static let range = 1...50

    public init() {}

    public func isDue(_ now: Date = .now) -> Bool {
        guard isOn, folder != nil else { return false }
        // A clock that was set back must not stop the backups
        guard let last, last <= now else { return true }
        return interval.next(after: last) <= now
    }

    /// Backups in the folder before stay as they are, unless it is the same one again
    public mutating func choose(_ folder: Data, name: String, isSame: Bool = false) {
        if !isSame { made = [] }
        self.folder = folder
        folderName = name
        problem = nil
    }

    /// Copies a finished backup into the folder. Older ones go only after it is there in full.
    public mutating func add(_ archive: URL, to folder: URL, at date: Date = .now) throws {
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        // What is deleted in Files is still there for a while, but nobody would look for backups in it
        guard manager.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue, !folder.pathComponents.contains(".Trash") else {
            throw APIError("The folder for backups is not there any more. Choose it again.")
        }
        var name = archive.lastPathComponent, number = 2
        while manager.fileExists(atPath: folder.appending(path: name).path) {
            name = "\(archive.deletingPathExtension().lastPathComponent)_\(number).\(archive.pathExtension)"
            number += 1
        }
        let target = folder.appending(path: name)
        do {
            try manager.copyItem(at: archive, to: target)
            let sizes = try [archive, target].map { try manager.attributesOfItem(atPath: $0.path)[.size] as? Int }
            guard sizes[0] != nil, sizes[0] == sizes[1] else { throw APIError("The backup was not written in full.") }
            size = sizes[0]
        } catch {
            try? manager.removeItem(at: target)
            throw error
        }
        made.append(name)
        last = date
        problem = nil
        guard isRolling else { return }
        var left: [String] = []
        for name in made.dropLast(max(keeps, 1)) {
            let old = folder.appending(path: name)
            // One that cannot be deleted now is tried again the next time
            if manager.fileExists(atPath: old.path), (try? manager.removeItem(at: old)) == nil { left.append(name) }
        }
        made = left + made.suffix(max(keeps, 1))
    }
}
