import Foundation
import Testing
@testable import ZuChatCore

struct TextTests {
    @Test func templates() {
        let values = ["message": "Hi", "role": "user", "date": "2026-01-02", "time": "10:00:00"]
        #expect(Template.render("{{ message }}", values) == "Hi")
        #expect(Template.render("[{{date}}] {{ message | upper }}", values) == "[2026-01-02] HI")
        #expect(Template.render("{% if role == \"user\" %}U: {{ message }}{% else %}A{% endif %}!", values) == "U: Hi!")
        #expect(Template.render("{% if role != 'user' %}X{% elseif time %}T{% endif %}", values) == "T")
    }

    @Test func regexRules() {
        var rule = RegexRule()
        rule.find = #"(\d+) cats"#
        rule.replacement = "$1 dogs"
        rule.scopes = [.assistant]
        #expect("3 cats".applying([rule], to: .assistant, visual: false) == "3 dogs")
        #expect("3 cats".applying([rule], to: .user, visual: false) == "3 cats")
        #expect("3 cats".applying([rule], to: .assistant, visual: true) == "3 cats")
        rule.find = "("
        #expect("(".applying([rule], to: .assistant, visual: false) == "(")
    }

    @Test func thinkTags() {
        var parts: [Part] = [.text("<think>one\ntwo</think>Answer")]
        parts.separateThinking(finished: false, startedAt: .now)
        #expect(parts[0].reasoning?.text == "one\ntwo")
        #expect(parts[1].text == "Answer")
        parts = [.text("<think>still")]
        parts.separateThinking(finished: false, startedAt: .now)
        #expect(parts[0].reasoning?.finishedAt == nil)
    }

    @Test func contextLimitMovesInSteps() {
        let messages = (0..<30).map { $0 % 2 == 0 ? Message.user("\($0)") : .assistant("\($0)") }
        #expect(messages.limited(to: 0).count == 30)
        let a = Array(messages.prefix(12)).limited(to: 10)
        let b = Array(messages.prefix(14)).limited(to: 10)
        #expect(a.first?.text == b.first?.text)
        #expect(a.count <= 10)
        var summary = messages
        summary[20].isCheckpoint = true
        #expect(summary.limited(to: 0).count == 10)
    }

    @Test func previewsHaveNoMarkdown() {
        #expect(Chat.previewLine("## Title\n**bold** and `code` [link](https://x.y)\n> quote") == "Title bold and code link quote")
    }

    @Test func dates() {
        let date = Date(millis: 1_767_612_600_500)
        #expect(DateText.parse(DateText.moment(date)) == date)
        #expect(DateText.parse(DateText.local(date)) == date)
        #expect(DateText.parse("2026-01-05T10:30:00.123456789Z") != nil)
    }

    @Test func calendarTimes() throws {
        #expect(try LocalTools.parseTime("2026-01-05T10:30:00Z").millis == 1_767_609_000_000)
        #expect(try LocalTools.parseTime("2026-01-05T10:30:00+01:00").millis == 1_767_605_400_000)
        #expect(try DateText.local(LocalTools.parseTime("2026-01-05")).hasPrefix("2026-01-05T00:00:00"))
        #expect(try LocalTools.parseTime("1767609000000").millis == 1_767_609_000_000)
        #expect(throws: APIError.self) { try LocalTools.parseTime("tomorrow") }
    }

    @Test func charts() throws {
        let chart = try ChartData(["style": "bar", "x_axis": ["data": ["a", "b"]], "series": [["values": [1, 2]]]])
        #expect(chart.series[0].points.map(\.y) == [1, 2])
        for bad: JSON in [
            ["style": "pie", "series": [["values": [1]]]], ["style": "bar", "series": []],
            ["style": "bar", "y_axis": ["min": 1], "series": [["values": [1]]]],
            ["style": "line", "x_axis": ["data": ["a"]], "series": [["values": [1, 2]]]],
            ["style": "scatter", "series": [["values": [1]]]],
            ["style": "line", "y_axis": ["scale": "log"], "series": [["values": [0]]]],
        ] { #expect(throws: APIError.self) { try ChartData(bad) } }
    }

    @Test func forbiddenNumbers() {
        #expect(ForbiddenContent.find(in: "card 4111 1111 1111 1111") == "a bank card number")
        #expect(ForbiddenContent.find(in: "order 4111 1111 1111 1112") == nil)
        #expect(ForbiddenContent.find(in: "ssn 123-45-6789") == "a social security number")
        #expect(ForbiddenContent.find(in: "11010519491231002X") == "an ID number")
        #expect(ForbiddenContent.find(in: "Phone 020 7946 0958") == nil)
    }

    @Test func memoryFiles() {
        let file = MemoryFile(path: "/topics/front-end.md", content: """
            ---
            name: front-end
            description: "Work: web"
            aliases: [ui, "web apps"]
            source: chat
            ---

            - [stated] Likes Swift
            """)
        #expect(file.title == "Front End")
        #expect(file.description == "Work: web")
        #expect(file.aliases == ["ui", "web apps"])
        #expect(file.displayBody == "- Likes Swift")
        #expect(file.folder == "/topics")
        let edited = MemoryFile(path: file.path, content: file.editing(title: "UI", description: "a: b", aliases: ["x"], body: "Text"))
        #expect(edited.title == "UI")
        #expect(edited.description == "a: b")
        #expect(edited.content.contains("source: chat"))
        #expect(edited.body == "Text")
        #expect(MemoryFile.normalize("topics/a.md") == "/topics/a.md")
        #expect(MemoryFile.normalize("/../a.md") == nil)
        #expect(MemoryFile.normalize("/a.txt") == nil)
    }
}
