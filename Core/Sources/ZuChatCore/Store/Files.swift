import Foundation

/// The app's own files. Messages name them by the path they have on Android, which stays valid when iOS moves
/// the app's folder and lets backups move both ways without rewriting messages.
public struct Files: Sendable {
    public static let prefix = "file:///data/user/0/com.hrn.zuchat/files/"
    public static let folders = ["upload", "fonts", "skills"]
    public let root: URL

    public init(_ root: URL) {
        self.root = root
        for folder in ["upload", "fonts"] {
            try? FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
    }

    /// Where a file named in a message is on this device; nil for web links and anything outside the folder
    public func locate(_ text: String) -> URL? {
        guard text.hasPrefix("file:") || text.hasPrefix("/"), let range = text.range(of: "/files/") else { return nil }
        let path = String(text[range.upperBound...])
        let decoded = path.removingPercentEncoding ?? path
        guard !decoded.isEmpty, !decoded.split(separator: "/").contains("..") else { return nil }
        return root.appending(path: decoded)
    }

    public func name(_ folder: String, _ file: String) -> String {
        Self.prefix + folder + "/" + (file.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file)
    }

    /// Saves under a new name and returns the text to put in a message
    public func save(_ data: Data, extension suffix: String, folder: String = "upload") throws -> String {
        let file = newID() + (suffix.isEmpty ? "" : ".\(suffix)")
        try data.write(to: root.appending(path: "\(folder)/\(file)"), options: .atomic)
        return name(folder, file)
    }

    public func add(_ source: URL, folder: String = "upload") throws -> String {
        let suffix = source.pathExtension
        let file = newID() + (suffix.isEmpty ? "" : ".\(suffix)")
        try FileManager.default.copyItem(at: source, to: root.appending(path: "\(folder)/\(file)"))
        return name(folder, file)
    }

    /// The copy's name, or the original when the file is gone
    public func duplicate(_ name: String) -> String {
        guard let source = locate(name) else { return name }
        return (try? add(source, folder: source.deletingLastPathComponent().lastPathComponent)) ?? name
    }

    public func delete(_ name: String) {
        if let url = locate(name) { try? FileManager.default.removeItem(at: url) }
    }

    public struct Entry: Sendable, Identifiable, Hashable {
        public var name: String
        public var url: URL
        public var bytes: Int
        public var date: Date
        public var id: String { name }
    }

    public func list(_ folder: String = "upload") -> [Entry] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: root.appending(path: folder), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return Entry(name: name(folder, url.lastPathComponent), url: url, bytes: values.fileSize ?? 0,
                         date: values.contentModificationDate ?? .distantPast)
        }.sorted { $0.date > $1.date }
    }

    public static func mime(_ suffix: String) -> String {
        switch suffix.lowercased() {
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "gif": "image/gif"
        case "webp": "image/webp"
        case "heic": "image/heic"
        case "mp4", "m4v": "video/mp4"
        case "mov": "video/quicktime"
        case "webm": "video/webm"
        case "mp3": "audio/mpeg"
        case "m4a": "audio/mp4"
        case "wav": "audio/wav"
        case "ogg": "audio/ogg"
        case "flac": "audio/flac"
        case "aac": "audio/aac"
        case "pdf": "application/pdf"
        case "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation"
        case "epub": "application/epub+zip"
        case "json": "application/json"
        default: "text/plain"
        }
    }
}
