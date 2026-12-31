import Foundation

/// What an assistant is told, as answers to a few questions instead of one text. Only this app has it.
public struct Setup: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init() { raw = [:] }

    public var role: String { get { raw["role", default: ""] } set { raw["role", default: ""] = newValue } }
    public var tone: String { get { raw["tone", default: ""] } set { raw["tone", default: ""] = newValue } }
    public var about: String { get { raw["about", default: ""] } set { raw["about", default: ""] = newValue } }
    /// Lists of the user, in any form. Each line knows when it was last changed.
    public var tracked: String { get { raw["tracked", default: ""] } set { track(newValue, on: Self.today) } }
    public var asksFollowUps: Bool {
        get { raw["followUps", default: true] } set { raw["followUps", default: true] = newValue }
    }
    public var praisesLess: Bool {
        get { raw["lessPraise", default: false] } set { raw["lessPraise", default: false] = newValue }
    }
    public var usesFewerEmoji: Bool {
        get { raw["fewerEmoji", default: false] } set { raw["fewerEmoji", default: false] = newValue }
    }

    static var today: String { String(DateText.local(.now).prefix(10)) }

    /// By line
    private(set) var days: [String: String] {
        get { (raw["trackedDays"].object ?? [:]).compactMapValues(\.string) }
        set { raw.set("trackedDays", .object(newValue.mapValues { .string($0) })) }
    }

    mutating func track(_ text: String, on day: String) {
        let known = days
        raw["tracked", default: ""] = text
        days = Dictionary(text.lines.map { ($0, known[$0] ?? day) }) { first, _ in first }
    }

    /// Whether anything came of it
    mutating func apply(_ proposal: Proposal, on day: String = Setup.today) -> Bool {
        guard let new = proposal.applied(to: tracked) else { return false }
        track(new.text, on: day)
        // A line that was only moved is not new by itself
        if let line = new.line { days[line] = day }
        return true
    }

    // MARK: What is sent

    public var text: String {
        var parts: [String] = []
        for (title, answer) in [("Your role", role), ("How you sound", tone), ("About the user", about)] where !answer.isBlank {
            parts.append("## \(title)\n\(answer.trimmed)")
        }
        if !tracked.isBlank { parts.append("## What you keep track of\n\(Prompts.tracked)\n<tracked_list>\n\(dated)\n</tracked_list>") }
        let rules = [asksFollowUps ? nil : Prompts.noFollowUps, praisesLess ? Prompts.lessPraise : nil, usesFewerEmoji ? Prompts.fewerEmoji : nil].compactMap(\.self)
        if !rules.isEmpty { parts.append("## Your replies\n" + rules.map { "- \($0)" }.joined(separator: "\n")) }
        return parts.joined(separator: "\n\n")
    }

    /// The day stands behind each line, except for headings
    private var dated: String {
        let days = days
        return tracked.trimmed.components(separatedBy: "\n").map { line in
            guard !line.isBlank, !line.trimmed.hasSuffix(":"), !line.hasPrefix("#"), let day = days[line.trimmed] else { return line }
            return "\(line) (\(day))"
        }.joined(separator: "\n")
    }
}

private extension String {
    /// Those with something in them
    var lines: [String] { components(separatedBy: "\n").map(\.trimmed).filter { !$0.isEmpty } }
}

/// A change to a list of the user that an assistant offers on a card. It is made only when the user approves.
public struct Proposal: Sendable, Hashable {
    public enum Action: String, Sendable, CaseIterable { case add, move, remove, change }
    public static let toolName = "propose_list_change"

    public let action: Action
    /// On the card, such as "Add to your backlog?"
    public let question: String
    /// The one that is there already
    public let line: String
    public let newLine: String
    /// The line it goes below
    public let below: String

    public init?(_ arguments: JSON) {
        guard let action = Action(rawValue: arguments["action"].string ?? "") else { return nil }
        self.action = action
        func text(_ key: String) -> String { (arguments[key].string ?? "").trimmed.replacing(/\s*\n\s*/, with: " ") }
        question = text("question")
        line = Self.bare(text("line"))
        newLine = Self.bare(text("new_line"))
        below = Self.bare(text("below"))
    }

    /// The list afterwards with the line that changed, or nil where the change makes no sense
    func applied(to list: String) -> (text: String, line: String?)? {
        var lines = list.components(separatedBy: "\n")
        func place(of text: String) -> Int? {
            guard !text.isEmpty else { return nil }
            let bare = lines.map { Self.bare($0.trimmed) }
            return bare.firstIndex(of: text) ?? bare.firstIndex { $0.caseInsensitiveCompare(text) == .orderedSame }
        }
        var changed: String?
        switch action {
        case .add:
            guard !newLine.isEmpty, place(of: newLine) == nil, let at = place(of: below) else { return nil }
            lines.insert(newLine, at: at + 1)
            changed = newLine
        case .move:
            guard let from = place(of: line), let to = place(of: below), from != to, from != to + 1 else { return nil }
            let moved = lines.remove(at: from)
            lines.insert(moved, at: from < to ? to : to + 1)
            changed = moved.trimmed
        case .remove:
            guard let at = place(of: line) else { return nil }
            lines.remove(at: at)
        case .change:
            guard !newLine.isEmpty, let at = place(of: line), lines[at].trimmed != newLine else { return nil }
            lines[at] = newLine
            changed = newLine
        }
        return (lines.joined(separator: "\n"), changed)
    }

    /// Without the day that is only there for the model
    private static func bare(_ line: String) -> String { line.replacing(/\s*\(\d{4}-\d{2}-\d{2}\)$/, with: "") }

    // MARK: How it ended

    public enum Outcome: String, Sendable { case made, dismissed, failed, passed }

    /// nil while the card waits
    public static func outcome(of tool: ToolCall) -> Outcome? {
        guard tool.isExecuted else { return nil }
        // One that could not be made has an error instead
        return (try? JSON(parsing: tool.outputText))?["status"].string.flatMap(Outcome.init) ?? .failed
    }

    static func answer(_ outcome: Outcome) -> [Part] {
        let note: JSON = switch outcome {
        case .made: "The user approved, and the list was changed."
        case .dismissed: "The user dismissed this. Do not offer it again."
        case .failed: "The user approved, but the list has changed in the meantime, so nothing was done."
        case .passed: "The user went on without an answer."
        }
        return [.text(JSON.object(["status": .string(outcome.rawValue), "note": note]).text)]
    }

    static func tool(for setup: Setup) -> Tool {
        Tool(
            name: toolName,
            description: """
                Offer one change to the user's own list in <tracked_list>. The user sees a card with your question and approves or dismisses it. \
                Give existing lines exactly as they are in the list, without the date behind them. \
                Actions: add puts new_line below an existing line, move puts line below another one, remove takes line out, change replaces line with new_line. \
                Write a new line in the same form as the lines around it.
                """,
            schema: .input([
                "question": .field("string", "What the card asks: a few words in the language of the user, about their list, such as \"Add to your backlog?\" or \"Have you watched this?\""),
                "action": .field("string", "What to do", options: Action.allCases.map(\.rawValue)),
                "line": .field("string", "For move, remove and change: the existing line"),
                "new_line": .field("string", "For add and change: the line as it should be"),
                "below": .field("string", "For add and move: the existing line it goes directly below, such as the heading or the last entry of its group"),
            ], required: ["question", "action"]),
            // One that cannot be made goes back to the model instead of to the user
            needsApproval: { Proposal($0)?.applied(to: setup.tracked) != nil }
        ) { _ in throw APIError("Not possible: an existing line was not found in <tracked_list>, the new line is there already, or nothing would change.") }
    }
}

extension Message {
    /// The reply is written, and all that comes after it are changes to a list, which the user may leave unanswered
    var endsWithProposals: Bool {
        guard let text = parts.lastIndex(where: { $0.text?.isBlank == false }) else { return false }
        let tools = parts[(text + 1)...].compactMap(\.tool)
        return !tools.isEmpty && tools.allSatisfy { $0.name == Proposal.toolName && ($0.isPending || Proposal.outcome(of: $0) != nil) }
    }
}
