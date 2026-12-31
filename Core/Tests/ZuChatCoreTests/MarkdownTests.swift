import Foundation
import Testing
@testable import ZuChatCore

struct MarkdownTests {
    @Test func growingTextIsClosed() {
        #expect(Markdown.closed("Some **bo") == "Some **bo**")
        #expect(Markdown.closed("Some **bold** and *it") == "Some **bold** and *it*")
        #expect(Markdown.closed("Some **") == "Some")
        #expect(Markdown.closed("Some **bold**") == "Some **bold**")
        #expect(Markdown.closed("Use `let x = a * b") == "Use `let x = a * b`")
        #expect(Markdown.closed("See [the page](https://exa") == "See the page")
        #expect(Markdown.closed("See ![a pict") == "See")
        #expect(Markdown.closed("It is $\\frac{1}{2") == "It is")
        #expect(Markdown.closed("It costs $5 and") == "It costs $5 and")
        #expect(Markdown.closed("Text\n\n$$x^2") == "Text\n\n")
        #expect(Markdown.closed("```swift\nlet a = **") == "```swift\nlet a = **")
        #expect(Markdown.closed("- one\n- **two") == "- one\n- **two**")
        #expect(Markdown.closed("* one\n* tw") == "* one\n* tw")
        #expect(Markdown.closed("2 * 3 is") == "2 * 3 is")
    }

    private func blocks(_ text: String, quotes: Bool = false) -> [Block] { Markdown(text, quotes: quotes).blocks }

    @Test func inlineStyles() {
        #expect(blocks("Hi **bold _both_** `a*b` ~~no~~ [site](https://a.b) H<sub>2</sub>O<br>next") == [.paragraph([
            Run("Hi "), Run("bold ", style: .bold), Run("both", style: [.bold, .italic]), Run(" "), Run("a*b", style: .code),
            Run(" "), Run("no", style: .strike), Run(" "), Run("site", link: "https://a.b"), Run(" H"), Run("2", style: .sub), Run("O"),
            Run("\n"), Run("next"),
        ])])
    }

    @Test func formulas() {
        #expect(blocks(#"Area \(a_1 * b_1\) and $x^2$, for $5 or $10."#) == [.paragraph([
            Run("Area "), Run("a_1 * b_1", isMath: true), Run(" and "), Run("x^2", isMath: true), Run(", for $5 or $10."),
        ])])
        #expect(blocks("So:\n$$\n\\frac{a}{b}\n$$\ndone") == [.paragraph([Run("So:")]), .math(#"\frac{a}{b}"#), .paragraph([Run("done")])])
        #expect(blocks("\\[x\n= y\\]") == [.math("x\n= y")])
        #expect(blocks("`$a$` and ``b ` $c$``") == [.paragraph([Run("$a$", style: .code), Run(" and "), Run("b ` $c$", style: .code)])])
        #expect(blocks("```\n$$x$$\n```\n$y$") == [.code(language: "", text: "$$x$$", isClosed: true), .paragraph([Run("y", isMath: true)])])
        #expect(blocks("being written $$x +") == [.paragraph([Run("being written $$x +")])])
        #expect(Markdown("$a$", maths: false).blocks == [.paragraph([Run("$a$")])])
    }

    @Test func codeBlocks() {
        #expect(blocks("```swift\nlet a = 1") == [.code(language: "swift", text: "let a = 1", isClosed: false)])
        #expect(blocks("```swift") == [.code(language: "swift", text: "", isClosed: false)])
        #expect(blocks("```swift\nlet a = 1\n```") == [.code(language: "swift", text: "let a = 1", isClosed: true)])
        #expect(blocks("~~~\na\n~~~\n\nb") == [.code(language: "", text: "a", isClosed: true), .paragraph([Run("b")])])
    }

    @Test func listsAndTables() {
        #expect(blocks("3. a\n4. b\n   - [x] c\n   - [ ] d") == [.list(start: 3, [
            .init(blocks: [.paragraph([Run("a")])]),
            .init(blocks: [.paragraph([Run("b")]), .list(start: nil, [
                .init(blocks: [.paragraph([Run("c")])], done: true), .init(blocks: [.paragraph([Run("d")])], done: false),
            ])]),
        ])])
        #expect(blocks("| a | b |\n|:-:|--:|\n| 1 | $x$ |") == [.table(.init(
            alignments: [.center, .trailing], header: [[Run("a")], [Run("b")]], rows: [[[Run("1")], [Run("x", isMath: true)]]]
        ))])
        #expect(blocks("# T\n> q\n\n---\n![cat](https://a.b/c.png)") == [
            .heading(1, [Run("T")]), .quote([.paragraph([Run("q")])]), .rule, .image(url: "https://a.b/c.png", title: "cat"),
        ])
    }

    @Test func copyingATable() throws {
        guard case .table(let table)? = blocks("| City | *People* |\n|:--|--:|\n| Leeds & [York](https://a.b/?c=1&d=2) | **812,000** |\n| a<br>b | $x$ |\n| Bath |").first else { throw APIError("No table") }
        #expect(table.tabbed == "City\tPeople\nLeeds & York\t812,000\na b\t$x$\nBath\t")
        #expect(table.html.contains("<th>City</th><th style=\"text-align:right\"><i>People</i></th>"))
        #expect(table.html.contains("<td>Leeds &amp; <a href=\"https://a.b/?c=1&amp;d=2\">York</a></td><td style=\"text-align:right\"><b>812,000</b></td>"))
        #expect(table.html.contains("<td>a<br>b</td>"))
    }

    @Test func quoting() {
        #expect(Markdown.quoting("One\n\nTwo\n", "Why?") == "> One\n>\n> Two\n\nWhy?")
        #expect(Markdown.quoting("One", "") == "> One")
        #expect(blocks(Markdown.quoting("One", "Why?")) == [.quote([.paragraph([Run("One")])]), .paragraph([Run("Why?")])])
    }

    @Test func details() {
        #expect(blocks("<details>\n<summary>More <b>here</b></summary>\n\n- a\n\n</details>\n\nend") == [
            .details([Run("More here")], [.list(start: nil, [.init(blocks: [.paragraph([Run("a")])])])]),
            .paragraph([Run("end")]),
        ])
        #expect(blocks("a <thing> b") == [.paragraph([Run("a "), Run("<thing>"), Run(" b")])])
    }

    @Test func quotesAndParagraphs() {
        #expect(blocks(#"He said "go **now**" twice"#, quotes: true) == [.paragraph([
            Run("He said "), Run("\"go ", style: .quoted), Run("now", style: [.bold, .quoted]), Run("\"", style: .quoted), Run(" twice"),
        ])])
        #expect(Markdown.paragraphs("a\nb\n\n- c\n- d\n\n```\ne\n\nf\n```") == ["a\nb", "- c\n- d", "```\ne\n\nf\n```"])
    }

    @Test func longTextIsFast() {
        let text = String(repeating: "Some **text** with $x_1$ and `code`.\n\n- item\n\n", count: 2000)
        let start = Date.now
        #expect(blocks(text).count == 4000)
        #expect(Date.now.timeIntervalSince(start) < 3)
    }

    @Test func highlighting() {
        func kinds(_ code: String, _ language: String) -> [String] {
            Highlighter.tokens(code, language: language).map { "\($0.kind):\(code[$0.range])" }
        }
        #expect(kinds("let a = \"x\\\"\" // hi 1", "swift") == ["keyword:let", "string:\"x\\\"\"", "comment:// hi 1"])
        #expect(kinds("print(f'{x}', 3.5) # c", "python") == ["function:print", "string:f'{x}'", "number:3.5", "comment:# c"])
        #expect(kinds("<a href=\"b\">c</a>", "html") == ["keyword:<a", "type:href", "string:\"b\"", "keyword:>", "keyword:</a", "keyword:>"])
        #expect(kinds("{\"a\": true, \"b\": -1}", "json") == ["type:\"a\"", "keyword:true", "type:\"b\"", "number:-1"])
        #expect(kinds("-- note\nSELECT 'a'", "sql") == ["comment:-- note", "keyword:SELECT", "string:'a'"])
        #expect(kinds("let 1", "plaintext").isEmpty)
    }
}

@Suite struct EditingTests {
    @Test func keepsWhatCannotBeEdited() {
        let picture = Part.image("file:///a.png"), other = Part.image("file:///b.png"), added = Part.image("file:///c.png")
        let tool = Part(.tool(ToolCall(id: "1", name: "x", output: [.text("ok")])))
        let message = Message(role: .assistant, parts: [.text("First"), tool, picture, other, .text("Last")])
        #expect(message.editableText == "Last")
        #expect(message.editableReasoning == nil)
        #expect(message.edited(text: "New", attachments: [other, added]) == [.text("First"), tool, other, .text("New"), added])
        #expect(Message(role: .user, parts: [picture]).edited(text: "Hi", attachments: []) == [.text("Hi")])
    }

    @Test func editsThinking() {
        let thought = Part(.reasoning(Reasoning("Old", finishedAt: .now)))
        let message = Message(role: .assistant, parts: [thought, .text("Reply")])
        #expect(message.editableReasoning == "Old")
        #expect(message.edited(text: "Reply", attachments: [], reasoning: "New").first?.reasoning?.text == "New")
        #expect(message.edited(text: "Reply", attachments: [], reasoning: "") == [.text("Reply")])
        var signed = thought
        signed.metadata = ["signature": "x"]
        #expect(Message(role: .assistant, parts: [signed, .text("Reply")]).editableReasoning == nil)
    }
}

@Suite struct CharacterCardTests {
    static let json = #"{"spec":"chara_card_v2","data":{"name":"Ada","description":"A mathematician","first_mes":"Hello!"}}"#

    @Test func readsJSON() throws {
        let assistant = try Assistant(characterCard: Data(Self.json.utf8))
        #expect(assistant.name == "Ada")
        #expect(assistant.systemPrompt == "You are roleplaying as Ada.\n\n## Description of the character\nA mathematician\n\n## Personality of the character\nEmpty\n\n## Scenario\nEmpty")
        #expect(assistant.presets.first?.text == "Hello!")
        #expect(throws: APIError.self) { try Assistant(characterCard: Data(#"{"spec":"other"}"#.utf8)) }
    }

    @Test func readsPictures() throws {
        func chunk(_ type: String, _ content: Data) -> Data {
            let length = UInt32(content.count)
            return Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: length >> $0) }) + Data(type.utf8) + content + Data(count: 4)
        }
        let picture = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + chunk("IHDR", Data(count: 13))
        let card = chunk("tEXt", Data("chara\0".utf8) + Data(Data(Self.json.utf8).base64EncodedString().utf8))
        #expect(try Assistant(characterCard: picture + card).name == "Ada")
        #expect(throws: APIError.self) { try Assistant(characterCard: picture) }
        #expect(throws: APIError.self) { try Assistant(characterCard: (picture + card).prefix(60)) }
    }

    private func gaps(_ text: String) -> [Bool] {
        guard case .list(_, let items) = Markdown(text).blocks.first else { return [] }
        return items.map(\.isApart)
    }

    @Test func onlyEmptyLinesMoveItemsApart() {
        #expect(gaps("- a\n- b\n\n- c\n- d") == [false, false, true, false])
        #expect(gaps("1. a\n   - x\n   - y\n\n2. b\n3. c") == [false, true, false])
        #expect(gaps("1. a\n\n   more\n2. b\n\n\n3. c") == [false, false, true])
    }

    @Test(arguments: ["1", "12.", "- ", "- [", "-", "> ", "| a | b", "| a | b |\n", "| a | b |\n|--"])
    func halfALineIsNotShown(_ end: String) {
        #expect(Markdown(Markdown.closed("Text\n" + end)).blocks == [.paragraph([Run("Text")])])
    }
}
