import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Text of attached documents, for models that cannot read the files themselves
enum Documents {
    static func text(_ url: URL, mime: String, device: Device) throws -> String {
        switch mime {
        case "application/pdf":
            guard let text = device.pdfText(url) else { throw APIError("The PDF cannot be read") }
            return text
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document":
            return try word(ZipReader(url))
        case "application/vnd.openxmlformats-officedocument.presentationml.presentation":
            return try slides(ZipReader(url))
        case "application/epub+zip": return try book(ZipReader(url))
        default:
            let data = try Data(contentsOf: url)
            return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        }
    }

    /// Puts the text of documents in front of what the user wrote
    static func expand(_ message: Message, files: Files, device: Device) -> Message {
        var texts: [Part] = []
        var message = message
        message.parts = message.parts.filter { part in
            guard case .document(let url, let name, let mime) = part.kind else { return true }
            let content: String
            if let file = files.locate(url), FileManager.default.fileExists(atPath: file.path) {
                content = (try? text(file, mime: mime, device: device)) ?? "[ERROR, failed to read file: \(name)]"
            } else {
                content = "[ERROR, file not found: \(name)]"
            }
            texts.append(.text("<UploadFile name=\"\(name)\">\n```\n\(content)\n```\n</UploadFile>"))
            return false
        }
        message.parts = texts + message.parts
        return message
    }

    // MARK: Office and EPUB

    private static func word(_ zip: ZipReader) throws -> String {
        guard let data = try zip.read("word/document.xml") else { throw APIError("Not a Word document") }
        guard let body = Element.parse(data).first("body") else { return "" }
        return body.children.map { block($0) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func block(_ element: Element) -> String {
        switch element.name {
        case "p":
            let text = runs(element)
            let style = element.first("pStyle")?["val"]?.lowercased() ?? ""
            if text.isBlank { return "" }
            if let level = style.last?.wholeNumberValue, style.hasPrefix("heading") {
                return String(repeating: "#", count: min(max(level, 1), 6)) + " " + text
            }
            if style == "title" { return "# " + text }
            if let list = element.first("numPr") {
                let depth = Int(list.first("ilvl")?["val"] ?? "") ?? 0
                return String(repeating: "  ", count: depth) + "- " + text
            }
            return text
        case "tbl":
            let rows = element.children.filter { $0.name == "tr" }.map { row in
                row.children.filter { $0.name == "tc" }.map { cell in
                    cell.children.map(block).filter { !$0.isEmpty }.joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
                }
            }
            return table(rows)
        case "sdt": return element.first("sdtContent")?.children.map(block).filter { !$0.isEmpty }.joined(separator: "\n\n") ?? ""
        default: return ""
        }
    }

    private static func table(_ rows: [[String]]) -> String {
        guard let first = rows.first else { return "" }
        func line(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        return ([line(first), line(first.map { _ in "---" })] + rows.dropFirst().map(line)).joined(separator: "\n")
    }

    /// The text of a paragraph, with tabs and line breaks
    private static func runs(_ element: Element) -> String {
        element.children.map { child in
            switch child.name {
            case "t": child.text
            case "tab": "\t"
            case "br", "cr": "\n"
            case "delText", "instrText", "pPr", "rPr": ""
            default: runs(child)
            }
        }.joined()
    }

    private static func slides(_ zip: ZipReader) throws -> String {
        func number(_ name: String) -> Int { Int(name.filter(\.isNumber)) ?? 0 }
        let names = zip.entries.map(\.name).filter { $0.wholeMatch(of: /ppt\/slides\/slide\d+\.xml/) != nil }.sorted { number($0) < number($1) }
        guard !names.isEmpty else { throw APIError("Not a presentation") }
        return try names.enumerated().map { index, name in
            var lines = ["## Slide \(index + 1)"]
            if let data = try zip.read(name) { lines += slideText(Element.parse(data)) }
            if let data = try zip.read("ppt/notesSlides/notesSlide\(number(name)).xml") {
                let notes = Element.parse(data).all("sp")
                    .filter { $0.first("ph")?["type"] == "body" }.flatMap(slideText)
                if !notes.isEmpty { lines.append("Notes: " + notes.joined(separator: "\n")) }
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private static func slideText(_ element: Element) -> [String] {
        if element.name == "tbl" {
            return [table(element.all("tr").map { $0.all("tc").map { $0.all("p").map(runs).joined(separator: " ") } })]
        }
        if element.name == "p" {
            let text = runs(element)
            return text.isBlank ? [] : [text]
        }
        return element.children.flatMap(slideText)
    }

    private static func book(_ zip: ZipReader) throws -> String {
        guard let container = try zip.read("META-INF/container.xml"),
              let path = Element.parse(container).first("rootfile")?["full-path"],
              let data = try zip.read(path) else { throw APIError("Not an EPUB book") }
        let package = Element.parse(data)
        let folder = path.split(separator: "/").dropLast().joined(separator: "/")
        let items = Dictionary(package.all("item").compactMap { item in item["id"].flatMap { id in item["href"].map { (id, $0) } } }) { $1 }
        var chapters: [String] = []
        if let title = package.first("title")?.allText.trimmed.nonBlank { chapters.append("# \(title)") }
        for reference in package.all("itemref") {
            guard let href = reference["idref"].flatMap({ items[$0] }) else { continue }
            let name = (folder.isEmpty ? "" : folder + "/") + (href.removingPercentEncoding ?? href)
            guard let page = try zip.read(name) else { continue }
            let text = (Element.parse(page).first("body").map(html) ?? "")
                .split(separator: "\n", omittingEmptySubsequences: false).map(\.trimmed).joined(separator: "\n")
                .replacing(/\n{3,}/, with: "\n\n").trimmed
            if !text.isEmpty { chapters.append(text) }
        }
        return chapters.joined(separator: "\n\n")
    }

    private static func html(_ element: Element) -> String {
        switch element.name {
        case "#text": return element.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .padded(like: element.text)
        case "br": return "\n"
        case "script", "style", "img", "svg": return ""
        case "h1", "h2", "h3", "h4", "h5", "h6":
            return "\n\n" + String(repeating: "#", count: element.name.last?.wholeNumberValue ?? 1) + " "
                + element.children.map(html).joined().trimmed + "\n\n"
        case "li": return "\n- " + element.children.map(html).joined().trimmed
        case "p", "div", "section", "blockquote", "ul", "ol", "tr", "table":
            return "\n\n" + element.children.map(html).joined().trimmed + "\n\n"
        case "td", "th": return element.children.map(html).joined().trimmed + "\t"
        default: return element.children.map(html).joined()
        }
    }
}

extension String {
    /// Keeps the space between a word and the tag next to it
    fileprivate func padded(like original: String) -> String {
        guard !isEmpty else { return original.isEmpty ? "" : " " }
        return (original.first?.isWhitespace == true ? " " : "") + self + (original.last?.isWhitespace == true ? " " : "")
    }
}

/// A parsed XML element; names are without their namespace prefix
final class Element {
    let name: String
    let attributes: [String: String]
    fileprivate(set) var children: [Element] = []
    fileprivate(set) var text = ""

    fileprivate init(_ name: String, _ attributes: [String: String] = [:]) {
        self.name = name
        self.attributes = attributes
    }

    subscript(key: String) -> String? { attributes[key] }

    func all(_ name: String) -> [Element] {
        children.flatMap { ($0.name == name ? [$0] : []) + $0.all(name) }
    }
    func first(_ name: String) -> Element? {
        for child in children {
            if child.name == name { return child }
            if let found = child.first(name) { return found }
        }
        return nil
    }
    var allText: String { name == "#text" ? text : children.map(\.allText).joined() }

    static func parse(_ data: Data) -> Element {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        // After an error the part read so far is still useful
        _ = parser.parse()
        return builder.root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        let root = Element("#root")
        lazy var stack = [root]

        private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String] = [:]
        ) {
            let element = Element(local(name), Dictionary(attributes.map { (local($0.key), $0.value) }) { $1 })
            stack[stack.count - 1].children.append(element)
            stack.append(element)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if stack.count > 1 { stack.removeLast() }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            let parent = stack[stack.count - 1]
            parent.text += string
            if let last = parent.children.last, last.name == "#text" {
                last.text += string
            } else {
                let element = Element("#text")
                element.text = string
                parent.children.append(element)
            }
        }
    }
}
