import Foundation

/// One Markdown file of a memory bank
public struct MemoryFile: Sendable, Hashable, Identifiable {
    public var path: String
    public var content: String
    public var updatedAt: Date
    public var id: String { path }

    public init(path: String, content: String, updatedAt: Date = .now) {
        self.path = path
        self.content = content
        self.updatedAt = updatedAt
    }

    public static let profile = "/profile.md"
    public static let preferences = "/preferences.md"
    static let maxBytes = 48 * 1024

    /// Changes with the content, so a write based on an old copy is refused
    public var version: String {
        // FNV-1a: only ever compared with versions from the same conversation
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in content.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let text = String(hash, radix: 16)
        return String((String(repeating: "0", count: 16 - text.count) + text).suffix(12))
    }

    public static func normalize(_ raw: String) -> String? {
        let text = raw.trimmed
        let path = text.hasPrefix("/") ? text : "/" + text
        guard path.count <= 128, path.hasSuffix(".md"), !path.contains("\\"),
              !path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return nil }
        let names = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard names.allSatisfy({ !$0.isBlank && $0.trimmed == $0 && !$0.hasPrefix(".") }) else { return nil }
        return path
    }

    // MARK: Header

    private var header: (fields: [(key: String, value: String)], body: String) {
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first?.trimmed == "---", let end = lines.dropFirst().firstIndex(where: { $0.trimmed == "---" }) else {
            return ([], content)
        }
        var fields: [(key: String, value: String)] = []
        for line in lines[1..<end] {
            if line.trimmed.hasPrefix("- "), !fields.isEmpty {
                let old = fields[fields.count - 1].value
                fields[fields.count - 1].value = (old.isEmpty ? "" : old + ", ") + line.trimmed.dropFirst(2).trimmed
            } else if let colon = line.firstIndex(of: ":"), !line[..<colon].isBlank {
                fields.append((line[..<colon].trimmed, line[line.index(after: colon)...].trimmed))
            }
        }
        return (fields, lines[(end + 1)...].joined(separator: "\n").trimmed)
    }

    private func field(_ key: String) -> String? { header.fields.first { $0.key == key }.map { Self.unquoted($0.value) } }

    private static func unquoted(_ text: String) -> String {
        for quote in ["\"", "'"] where text.count >= 2 && text.hasPrefix(quote) && text.hasSuffix(quote) {
            return String(text.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
        }
        return text
    }

    public var description: String { field("description") ?? "" }

    public var aliases: [String] {
        let list = field("aliases") ?? ""
        return list.trimmingCharacters(in: ["[", "]"]).split(separator: ",").map { Self.unquoted($0.trimmed) }.filter { !$0.isEmpty }
    }

    public var title: String {
        if let title = field("title")?.nonBlank { return title }
        let name = path.split(separator: "/").last?.dropLast(3) ?? ""
        return name.split { "-_ ".contains($0) }.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    public var body: String { header.body }
    /// `[stated]` marks what the user said themselves; it is meant for the model
    public var displayBody: String {
        body.replacing(/^(\s*[-*+]\s+)\[stated\]\s*/.anchorsMatchLineEndings().ignoresCase()) { String($0.1) }
    }

    public var folder: String {
        let folder = path.split(separator: "/").dropLast().joined(separator: "/")
        return "/" + folder
    }

    /// The file with the fields of the edit page; other header fields stay
    public func editing(title: String, description: String, aliases: [String], body: String) -> String {
        func line(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        func quoted(_ text: String) -> String {
            text.contains(where: { ":#\"'[]{},&*!|>%@`".contains($0) })
                ? "\"\(text.replacingOccurrences(of: "\"", with: "\\\""))\"" : text
        }
        var fields = [("name", String(path.split(separator: "/").last?.dropLast(3) ?? ""))]
        if !title.isBlank { fields.append(("title", quoted(line(title)))) }
        if !description.isBlank { fields.append(("description", quoted(line(description)))) }
        if !aliases.isEmpty { fields.append(("aliases", "[" + aliases.map { quoted(line($0)) }.joined(separator: ", ") + "]")) }
        fields += header.fields.filter { !["name", "title", "description", "aliases"].contains($0.key) }.map { ($0.key, $0.value) }
        return "---\n" + fields.map { "\($0.0): \($0.1)" }.joined(separator: "\n") + "\n---\n\n" + body.trimmed + "\n"
    }
}

extension [MemoryFile] {
    /// Profile and preferences first, then by folder
    public var grouped: [(folder: String, files: [MemoryFile])] {
        let first = [MemoryFile.profile, MemoryFile.preferences]
        let folders = ["/", "/topics", "/areas", "/people"]
        func rank(_ item: String, _ list: [String]) -> Int { list.firstIndex(of: item) ?? list.count }
        return Dictionary(grouping: self, by: \.folder)
            .map { ($0.key, $0.value.sorted { (rank($0.path, first), $0.path) < (rank($1.path, first), $1.path) }) }
            .sorted { (rank($0.0, folders), $0.0) < (rank($1.0, folders), $1.0) }
    }
}

/// ID and card numbers are never kept, whatever the model decides
enum ForbiddenContent {
    static func find(in text: String) -> String? {
        for match in text.matches(of: /[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx]/)
        where stands(match.range, in: text, besides: "") && isChineseID(match.output) { return "an ID number" }
        for match in text.matches(of: /(\d{3})-(\d{2})-(\d{4})/) where stands(match.range, in: text, besides: "-") {
            let (a, b, c) = (match.1, match.2, match.3)
            if a != "000", a != "666", !a.hasPrefix("9"), b != "00", c != "0000" { return "a social security number" }
        }
        for match in text.matches(of: /\d(?:[ \-]?\d){14,18}/) where stands(match.range, in: text, besides: "-") {
            if isCard(match.output.filter(\.isNumber)) { return "a bank card number" }
        }
        return nil
    }

    /// Not part of a longer number
    private static func stands(_ range: Range<String.Index>, in text: String, besides extra: String) -> Bool {
        func joins(_ c: Character) -> Bool { c.isNumber || extra.contains(c) }
        let before = range.lowerBound > text.startIndex && joins(text[text.index(before: range.lowerBound)])
        let after = range.upperBound < text.endIndex && joins(text[range.upperBound])
        return !before && !after
    }

    private static func isCard(_ digits: String) -> Bool {
        let sum = digits.reversed().enumerated().reduce(0) { sum, item in
            let digit = item.element.wholeNumberValue ?? 0
            return sum + (item.offset % 2 == 0 ? digit : digit > 4 ? digit * 2 - 9 : digit * 2)
        }
        return sum % 10 == 0
    }

    private static func isChineseID(_ text: Substring) -> Bool {
        let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
        let sum = zip(text, weights).reduce(0) { $0 + ($1.0.wholeNumberValue ?? 0) * $1.1 }
        return Array("10X98765432")[sum % 11] == text.uppercased().last
    }
}
