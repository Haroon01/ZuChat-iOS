import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// A piece of text with one look
public struct Run: Sendable, Hashable {
    public struct Style: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1), italic = Style(rawValue: 2), strike = Style(rawValue: 4)
        public static let code = Style(rawValue: 8), quoted = Style(rawValue: 16)
        public static let sub = Style(rawValue: 32), sup = Style(rawValue: 64), underline = Style(rawValue: 128)
    }
    public var text: String
    public var style: Style = []
    public var link: String?
    /// The text is a LaTeX formula
    public var isMath = false

    public init(_ text: String, style: Style = [], link: String? = nil, isMath: Bool = false) {
        self.text = text
        self.style = style
        self.link = link
        self.isMath = isMath
    }
}

public indirect enum Block: Sendable, Hashable {
    public struct Item: Sendable, Hashable {
        public var blocks: [Block]
        /// Set for a task list
        public var done: Bool?
        /// An empty line above it
        public var isApart = false
        /// An empty line below its first block
        public var isLoose = false

        public init(blocks: [Block], done: Bool? = nil, isApart: Bool = false, isLoose: Bool = false) {
            self.blocks = blocks
            self.done = done
            self.isApart = isApart
            self.isLoose = isLoose
        }
    }
    public enum Alignment: Sendable { case leading, center, trailing }
    public struct Table: Sendable, Hashable {
        public var alignments: [Alignment]
        public var header: [[Run]]
        public var rows: [[[Run]]]
    }

    case paragraph([Run])
    case heading(Int, [Run])
    case code(language: String, text: String, isClosed: Bool)
    case math(String)
    case image(url: String, title: String)
    case quote([Block])
    /// start is nil for bullets
    case list(start: Int?, [Item])
    case table(Table)
    case details([Run], [Block])
    case rule
}

extension Block.Table {
    /// For spreadsheets and plain text: a line for each row, with tabs between its cells
    public var tabbed: String {
        ([header] + rows).map { row in
            columns.map { cell(row, $0).map(\.plain).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ") }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    /// For notes and documents, which make a table of their own from it
    public var html: String {
        func line(_ row: [[Run]], _ tag: String) -> String {
            "<tr>" + columns.map { column in
                let side = switch alignments.indices.contains(column) ? alignments[column] : .leading {
                case .leading: ""
                case .center: " style=\"text-align:center\""
                case .trailing: " style=\"text-align:right\""
                }
                return "<\(tag)\(side)>\(cell(row, column).map(\.html).joined())</\(tag)>"
            }.joined() + "</tr>"
        }
        return "<meta charset=\"utf-8\"><table><thead>\(line(header, "th"))</thead><tbody>\(rows.map { line($0, "td") }.joined())</tbody></table>"
    }

    private var columns: Range<Int> { 0..<max(alignments.count, 1) }
    private func cell(_ row: [[Run]], _ column: Int) -> [Run] { row.indices.contains(column) ? row[column] : [] }
}

private extension Run {
    /// Marks of sources say nothing outside of the chat
    var isSource: Bool { link != nil && text.hasPrefix("citation,") }
    var plain: String { isSource ? "" : isMath ? "$\(text)$" : text }

    var html: String {
        guard !isSource else { return "" }
        func safe(_ text: String) -> String {
            text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
        }
        var result = safe(plain).replacing("\n", with: "<br>")
        for (mark, tag) in [(Style.code, "code"), (.sub, "sub"), (.sup, "sup"), (.underline, "u"), (.strike, "s"), (.italic, "i"), (.bold, "b")] where style.contains(mark) {
            result = "<\(tag)>\(result)</\(tag)>"
        }
        return link.map { "<a href=\"\(safe($0))\">\(result)</a>" } ?? result
    }
}

public struct Markdown: Sendable, Hashable {
    public var blocks: [Block]

    /// The text as a quote, with what is said about it below
    public static func quoting(_ quote: String, _ text: String) -> String {
        let lines = quote.trimmingCharacters(in: .newlines).split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? ">" : "> \($0)" }
        return (lines.joined(separator: "\n") + "\n\n" + text).trimmingCharacters(in: .newlines)
    }

    public init(_ text: String, maths: Bool = true, quotes: Bool = false) {
        var reader = Reader(maths: maths, quotes: quotes)
        blocks = reader.read(text)
    }

    /// Closes what is still open at the end of growing text, so that `**bo` is bold from its first letter
    /// and half a link or formula does not show its code
    public static func closed(_ text: String) -> String {
        let fences = text.split(separator: "\n").count { $0.drop { $0 == " " }.hasPrefix("```") }
        guard fences.isMultiple(of: 2) else { return text }
        let text = whole(text)
        let start = text.range(of: "\n\n", options: .backwards)?.upperBound ?? text.startIndex
        var end = text[start...]
        let formulas = end.ranges(of: "$$")
        if !formulas.count.isMultiple(of: 2), let open = formulas.last { return String(text[..<open.lowerBound]) }
        if let open = end.firstMatch(of: /\$(?=[^$\s])[^$\n]*\\[^$\n]*$/) { end = end[..<open.range.lowerBound] }
        if let open = end.firstMatch(of: /!\[[^\]\n]*(\](\([^)\n]*)?)?$/) { end = end[..<open.range.lowerBound] }
        var line = String(end)
        if let open = line.firstMatch(of: /\[([^\[\]\n]*)\]\([^)\n]*$/) { line.replaceSubrange(open.range, with: String(open.output.1)) }
        while let last = line.last, "*_`~ ".contains(last) {
            // After a letter it closes something, unless there is one too many
            let before = line.last { $0 != last }
            if last != " ", before?.isWhitespace == false, line.count(where: { $0 == last }).isMultiple(of: 2) { break }
            line.removeLast()
        }
        if !line.count(where: { $0 == "`" }).isMultiple(of: 2) { return text[..<start] + line + "`" }
        let bold = line.ranges(of: "**").count
        // A star with room on both sides, or a bullet, is just a star
        let letters = Array(line.replacing("**", with: ""))
        let single = letters.indices.count { i in
            letters[i] == "*" && ((i + 1 < letters.count && !letters[i + 1].isWhitespace) || (i > 0 && !letters[i - 1].isWhitespace))
        }
        if !single.isMultiple(of: 2) { line += "*" }
        if !bold.isMultiple(of: 2) { line += "**" }
        if !line.ranges(of: "~~").count.isMultiple(of: 2) { line += "~~" }
        return text[..<start] + line
    }

    /// Without a last line that may still become something else. "1" or "-" would be read as text for a moment, and a table would change its
    /// width with every letter of a new row.
    private static func whole(_ text: String) -> String {
        guard let end = text.lastIndex(of: "\n") else { return text.wholeMatch(of: half) == nil ? text : "" }
        let line = text[text.index(after: end)...]
        var kept = line.isEmpty || line.wholeMatch(of: half) == nil && !isRow(line) ? text[...] : text[...end]
        // The first row waits for the line below it, which makes it a table
        let rows = kept.split(separator: "\n", omittingEmptySubsequences: false)
        if kept.last == "\n", rows.count > 1, isRow(rows[rows.count - 2]), rows.count == 2 || !isRow(rows[rows.count - 3]) { kept = kept.dropLast(rows[rows.count - 2].count + 1) }
        return String(kept)
    }

    private static func isRow(_ line: Substring) -> Bool { line.drop { $0 == " " || $0 == ">" }.first == "|" }
    private nonisolated(unsafe) static let half = /[ \t>]*(?:[-+*=_#|]+|\d{1,9}[.)]?|(?:[-+*]|\d{1,9}[.)])[ \t]+(?:\[[ xX]?\]?|\*+|`))?[ \t]*/

    /// The text of the top-level blocks, one bubble each
    public static func paragraphs(_ text: String) -> [String] {
        _ = Reader.setup
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let document = Reader.parse(text) else { return [text] }
        defer { cmark_node_free(document) }
        let parts = Reader.children(document).compactMap { node -> String? in
            let start = Int(cmark_node_get_start_line(node)) - 1, end = Int(cmark_node_get_end_line(node))
            guard start >= 0, end > start, end <= lines.count else { return nil }
            return lines[start..<end].joined(separator: "\n").trimmingCharacters(in: .newlines).nonBlank
        }
        return parts.isEmpty ? [text] : parts
    }
}

private struct Reader {
    let maths: Bool
    let quotes: Bool
    private var formulas: [(latex: String, isBlock: Bool)] = []

    init(maths: Bool, quotes: Bool) {
        self.maths = maths
        self.quotes = quotes
    }

    static let setup: Void = cmark_gfm_core_extensions_ensure_registered()

    static func parse(_ text: String) -> UnsafeMutablePointer<cmark_node>? {
        _ = setup
        guard let parser = cmark_parser_new(CMARK_OPT_UNSAFE | CMARK_OPT_STRIKETHROUGH_DOUBLE_TILDE) else { return nil }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tasklist"] {
            if let ext = cmark_find_syntax_extension(name) { cmark_parser_attach_syntax_extension(parser, ext) }
        }
        var text = text
        text.withUTF8 { bytes in
            bytes.withMemoryRebound(to: CChar.self) { cmark_parser_feed(parser, $0.baseAddress, $0.count) }
        }
        return cmark_parser_finish(parser)
    }

    mutating func read(_ text: String) -> [Block] {
        let text = maths ? hidingFormulas(text) : text
        guard let document = Self.parse(text) else { return [.paragraph([Run(text)])] }
        defer { cmark_node_free(document) }
        return blocks(document, endsText: !text.hasSuffix("\n"), text)
    }

    // MARK: Formulas

    /// Swaps formulas for a mark that the Markdown parser leaves alone, as it would change their \ and _
    private mutating func hidingFormulas(_ text: String) -> String {
        guard text.contains("$") || text.contains("\\(") || text.contains("\\[") else { return text }
        let bytes = Array(text.utf8), count = bytes.count
        let dollar = UInt8(ascii: "$"), slash = UInt8(ascii: "\\"), tick = UInt8(ascii: "`"), newline = UInt8(ascii: "\n")
        var result: [UInt8] = [], i = 0, isLineStart = true

        func length(_ byte: UInt8, _ at: Int) -> Int {
            var end = at
            while end < count, bytes[end] == byte { end += 1 }
            return end - at
        }
        func lineEnd(_ at: Int) -> Int { bytes[at...].firstIndex(of: newline) ?? count }
        func isBlank(_ range: Range<Int>) -> Bool { bytes[range].allSatisfy { $0 <= 32 } }
        /// Where a formula ends. An empty line ends a paragraph, so marks around one do not belong together.
        func end(_ mark: [UInt8], _ from: Int) -> Int? {
            var at = from, hasText = false
            while at + mark.count <= count {
                if bytes[at] == mark[0], bytes[(at + 1)..<(at + mark.count)].elementsEqual(mark.dropFirst()) { return hasText ? at : nil }
                if bytes[at] == newline, hasText, at + 1 < count, isBlank((at + 1)..<lineEnd(at + 1)), !isBlank((at + 1)..<count) { return nil }
                if bytes[at] > 32 { hasText = true }
                at += bytes[at] == slash && mark[0] == dollar ? 2 : 1
            }
            return nil
        }
        /// "$5 and $10" is money: a short formula has no space inside its marks and no digit after them
        func shortEnd(_ from: Int) -> Int? {
            guard from < count, bytes[from] > 32, bytes[from] != dollar else { return nil }
            var at = from
            while at < count, bytes[at] != newline {
                if bytes[at] == dollar {
                    let isDigit = at + 1 < count && (48...57).contains(bytes[at + 1])
                    return bytes[at - 1] > 32 && !isDigit ? at : nil
                }
                at += bytes[at] == slash ? 2 : 1
            }
            return nil
        }
        func hide(_ from: Int, _ to: Int, isBlock: Bool, _ after: Int) {
            result += Array("\u{E000}\(formulas.count)\u{E001}".utf8)
            formulas.append((String(decoding: bytes[from..<to], as: UTF8.self).trimmed, isBlock))
            i = after
        }

        while i < count {
            let byte = bytes[i]
            if isLineStart {
                var at = i
                while at < count, [32, 9, UInt8(ascii: ">")].contains(bytes[at]) { at += 1 }
                if at < count, bytes[at] == tick || bytes[at] == UInt8(ascii: "~"), length(bytes[at], at) >= 3 {
                    // A code block: copied up to its closing fence
                    let fence = bytes[at], size = length(fence, at)
                    var line = min(lineEnd(at) + 1, count)
                    while line < count {
                        let next = min(lineEnd(line) + 1, count)
                        var start = line
                        while start < next, [32, 9, UInt8(ascii: ">")].contains(bytes[start]) { start += 1 }
                        let marks = length(fence, start)
                        line = next
                        if marks >= size, isBlank(min(start + marks, next)..<next) { break }
                    }
                    result += bytes[i..<line]
                    i = line
                    continue
                }
            }
            isLineStart = byte == newline
            if byte == tick {
                let size = length(tick, i)
                var at = i + size, close: Int?
                while let next = bytes[at...].firstIndex(of: tick) {
                    let found = length(tick, next)
                    at = next + found
                    if found == size { close = at; break }
                }
                let stop = close ?? (i + size)
                result += bytes[i..<stop]
                i = stop
                continue
            }
            if byte == dollar {
                if i + 1 < count, bytes[i + 1] == dollar {
                    if let close = end([dollar, dollar], i + 2) { hide(i + 2, close, isBlock: true, close + 2); continue }
                    result += [dollar, dollar]
                    i += 2
                    continue
                }
                if let close = shortEnd(i + 1) { hide(i + 1, close, isBlock: false, close + 1); continue }
            } else if byte == slash, i + 1 < count {
                let next = bytes[i + 1]
                if next == UInt8(ascii: "("), let close = end([slash, UInt8(ascii: ")")], i + 2) {
                    hide(i + 2, close, isBlock: false, close + 2)
                    continue
                }
                if next == UInt8(ascii: "["), let close = end([slash, UInt8(ascii: "]")], i + 2) {
                    hide(i + 2, close, isBlock: true, close + 2)
                    continue
                }
                if next != newline {
                    result += [byte, next]
                    i += 2
                    continue
                }
            }
            result.append(byte)
            i += 1
        }
        return String(decoding: result, as: UTF8.self)
    }

    // MARK: Blocks

    private typealias Pointer = UnsafeMutablePointer<cmark_node>

    private func children(_ node: Pointer) -> [Pointer] {
        Self.children(node)
    }

    static func children(_ node: UnsafeMutablePointer<cmark_node>) -> [UnsafeMutablePointer<cmark_node>] {
        var result: [Pointer] = [], next = cmark_node_first_child(node)
        while let node = next {
            result.append(node)
            next = cmark_node_next(node)
        }
        return result
    }

    private func string(_ text: UnsafePointer<CChar>?) -> String { text.map { String(cString: $0) } ?? "" }

    private func name(_ node: Pointer) -> String { string(cmark_node_get_type_string(node)) }

    private func blocks(_ parent: Pointer, endsText: Bool = false, _ text: String = "") -> [Block] {
        var result: [Block] = []
        var nodes = children(parent)[...]
        while let node = nodes.popFirst() {
            switch name(node) {
            case "paragraph": result += paragraph(node)
            case "heading": result.append(.heading(Int(cmark_node_get_heading_level(node)), runs(node)))
            case "code_block":
                var code = string(cmark_node_get_literal(node))
                if code.hasSuffix("\n") { code.removeLast() }
                let language = string(cmark_node_get_fence_info(node)).split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
                result.append(.code(language: language, text: code, isClosed: !isOpen(node, text)))
            case "block_quote": result.append(.quote(blocks(node)))
            case "list": result.append(list(node))
            case "table": result.append(table(node))
            case "thematic_break": result.append(.rule)
            case "html_block": result += html(string(cmark_node_get_literal(node)), &nodes)
            case "footnote_definition": result += blocks(node)
            default: result += blocks(node)
            }
        }
        return result
    }

    /// While a reply is being written, its last code block has no closing fence yet
    private func isOpen(_ node: Pointer, _ text: String) -> Bool {
        guard cmark_node_next(node) == nil, !text.isEmpty else { return false }
        var length: Int32 = 0, offset: Int32 = 0
        var character: CChar = 0
        guard cmark_node_get_fenced(node, &length, &offset, &character) != 0 else { return false }
        let last = text.split(separator: "\n").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let fence = character == CChar(UInt8(ascii: "~")) ? "~" : "`"
        let start = Int(cmark_node_get_start_line(node))
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).count
        return lines <= start || last.count < Int(length) || last.contains { String($0) != fence }
    }

    private func paragraph(_ node: Pointer) -> [Block] {
        var result: [Block] = [], line: [Run] = []
        func flush() {
            while line.last?.text.isBlank == true { line.removeLast() }
            line.removeAll { $0.text.isEmpty }
            while line.first?.text.isBlank == true { line.removeFirst() }
            if let first = line.first, !first.isMath { line[0].text = String(first.text.drop(while: \.isWhitespace)) }
            if !line.isEmpty { result.append(.paragraph(quotes ? markingQuotes(line) : line)) }
            line = []
        }
        for piece in pieces(node, Run("")) {
            switch piece {
            case .run(let run): line.append(run)
            case .block(let block): flush(); result.append(block)
            }
        }
        flush()
        return result
    }

    private func list(_ node: Pointer) -> Block {
        let isOrdered = cmark_node_get_list_type(node) == CMARK_ORDERED_LIST
        // cmark only knows whether a whole list is loose, which moves all of it apart while it is still being written
        var above: Pointer?
        let items = children(node).map { item in
            var done: Bool?
            if name(item) == "tasklist" { done = cmark_gfm_extensions_get_tasklist_item_checked(item) }
            let parts = children(item), isApart = above.map { hasEmptyLine($0, item) } ?? false
            above = item
            return Block.Item(blocks: blocks(item), done: done, isApart: isApart, isLoose: parts.count > 1 && hasEmptyLine(parts[0], parts[1]))
        }
        return .list(start: isOrdered ? Int(cmark_node_get_list_start(node)) : nil, items)
    }

    /// Between these two. A list ends with the empty lines after it, so its last text counts.
    private func hasEmptyLine(_ upper: Pointer, _ lower: Pointer) -> Bool {
        var last = upper
        while ["list", "item", "tasklist", "block_quote"].contains(name(last)), let child = cmark_node_last_child(last) { last = child }
        return cmark_node_get_start_line(lower) > cmark_node_get_end_line(last) + 1
    }

    private func table(_ node: Pointer) -> Block {
        let count = Int(cmark_gfm_extensions_get_table_columns(node))
        let codes = cmark_gfm_extensions_get_table_alignments(node)
        let alignments: [Block.Alignment] = (0..<count).map { i in
            switch codes?[i] {
            case UInt8(ascii: "c"): .center
            case UInt8(ascii: "r"): .trailing
            default: .leading
            }
        }
        let rows = children(node).map { row in children(row).map { runs($0) } }
        return .table(.init(alignments: alignments, header: rows.first ?? [], rows: Array(rows.dropFirst())))
    }

    private func html(_ text: String, _ rest: inout ArraySlice<Pointer>) -> [Block] {
        guard text.lowercased().hasPrefix("<details") else {
            let plain = text.replacing(/(?s)<!--.*?-->|<\/?[a-zA-Z][^>]*>/, with: "").trimmed
            return plain.isEmpty ? [] : [.paragraph([Run(plain)])]
        }
        let summary = text.firstMatch(of: /(?s)<summary[^>]*>(.*?)<\/summary>/.ignoresCase())
        let title = summary.map { String($0.output.1).replacing(/<[^>]*>/, with: "").trimmed } ?? "Details"
        var inside = String(summary.map { text[$0.range.upperBound...] } ?? text[...].drop { $0 != ">" }.dropFirst())
        var content: [Block] = []
        if let end = inside.range(of: "</details>", options: .caseInsensitive) {
            inside = String(inside[..<end.lowerBound])
        } else {
            let end = rest.firstIndex { name($0) == "html_block" && string(cmark_node_get_literal($0)).lowercased().contains("</details>") }
            let holder = cmark_node_new(CMARK_NODE_DOCUMENT)
            defer { cmark_node_free(holder) }
            for node in rest[..<(end ?? rest.endIndex)] { cmark_node_append_child(holder, node) }
            if let holder { content = blocks(holder) }
            rest = end.map { rest[($0 + 1)...] } ?? []
        }
        let plain = inside.replacing(/<[^>]*>/, with: "").trimmed
        if !plain.isEmpty { content.insert(.paragraph([Run(plain)]), at: 0) }
        return [.details([Run(title)], content)]
    }

    // MARK: Text

    private enum Piece { case run(Run), block(Block) }

    private func runs(_ node: Pointer) -> [Run] {
        let line = pieces(node, Run("")).map { piece -> Run in
            switch piece {
            case .run(let run): run
            case .block(.math(let latex)): Run(latex, isMath: true)
            case .block(.image(let url, let title)): Run(title.nonBlank ?? "Image", link: url)
            case .block: Run("")
            }
        }
        return quotes ? markingQuotes(line) : line
    }

    private func pieces(_ parent: Pointer, _ base: Run) -> [Piece] {
        var result: [Piece] = []
        var base = base
        for node in children(parent) {
            var run = base
            switch name(node) {
            case "text": result += splitting(string(cmark_node_get_literal(node)), base)
            case "softbreak": run.text = "\n"; result.append(.run(run))
            case "linebreak": run.text = "\n"; result.append(.run(run))
            case "code":
                run.text = string(cmark_node_get_literal(node))
                run.style.insert(.code)
                result.append(.run(run))
            case "strong": run.style.insert(.bold); result += pieces(node, run)
            case "emph": run.style.insert(.italic); result += pieces(node, run)
            case "strikethrough": run.style.insert(.strike); result += pieces(node, run)
            case "link": run.link = string(cmark_node_get_url(node)); result += pieces(node, run)
            case "image":
                let title = pieces(node, Run("")).compactMap { if case .run(let r) = $0 { r.text } else { nil } }.joined()
                result.append(.block(.image(url: string(cmark_node_get_url(node)), title: title)))
            case "html_inline":
                let tag = string(cmark_node_get_literal(node)).lowercased()
                if tag.hasPrefix("<br") {
                    run.text = "\n"
                    result.append(.run(run))
                } else if let style = Self.style(tag) {
                    if tag.hasPrefix("</") { base.style.remove(style) } else { base.style.insert(style) }
                } else if tag.wholeMatch(of: /<\/?(a|span|font|div|p|small|center|mark|big|tt|details|summary|img)\b[^>]*>|<!--.*/) == nil {
                    run.text = string(cmark_node_get_literal(node))
                    result.append(.run(run))
                }
            default: result += pieces(node, run)
            }
        }
        return result
    }

    private static func style(_ tag: String) -> Run.Style? {
        switch tag.trimmingCharacters(in: ["<", ">", "/"]) {
        case "b", "strong": .bold
        case "i", "em": .italic
        case "s", "del", "strike": .strike
        case "u", "ins": .underline
        case "sub": .sub
        case "sup": .sup
        case "code", "kbd": .code
        default: nil
        }
    }

    private func splitting(_ text: String, _ base: Run) -> [Piece] {
        guard text.contains("\u{E000}") else { return [.run(with(base, text))] }
        var result: [Piece] = [], from = text.startIndex
        for match in text.matches(of: /\x{E000}(\d+)\x{E001}/) {
            if match.range.lowerBound > from { result.append(.run(with(base, String(text[from..<match.range.lowerBound])))) }
            from = match.range.upperBound
            guard let index = Int(match.output.1), formulas.indices.contains(index) else { continue }
            var run = with(base, formulas[index].latex)
            run.isMath = true
            result.append(formulas[index].isBlock ? .block(.math(formulas[index].latex)) : .run(run))
        }
        if from < text.endIndex { result.append(.run(with(base, String(text[from...])))) }
        return result
    }

    private func with(_ run: Run, _ text: String) -> Run {
        var run = run
        run.text = text
        return run
    }

    /// Marks what stands between quotation marks, also across runs
    private func markingQuotes(_ line: [Run]) -> [Run] {
        let shown = line.map { $0.style.contains(.code) || $0.isMath ? String(repeating: "\u{FFFC}", count: $0.text.count) : $0.text }.joined()
        let ranges = shown.matches(of: /"[^"\n]+"|“[^”\n]+”|«[^»\n]+»/).map {
            shown.distance(from: shown.startIndex, to: $0.range.lowerBound)..<shown.distance(from: shown.startIndex, to: $0.range.upperBound)
        }
        guard !ranges.isEmpty else { return line }
        var result: [Run] = [], offset = 0
        for run in line {
            var current = with(run, ""), isQuoted: Bool?
            for (i, character) in run.text.enumerated() {
                let now = ranges.contains { $0.contains(offset + i) }
                if now != isQuoted, !run.isMath, !run.style.contains(.code) {
                    if !current.text.isEmpty { result.append(current) }
                    current = with(run, "")
                    if now { current.style.insert(.quoted) }
                    isQuoted = now
                }
                current.text.append(character)
            }
            if !current.text.isEmpty { result.append(current) }
            offset += run.text.count
        }
        return result
    }
}
