import Foundation

/// Facts filled into prompts, as {{cur_date}} or {cur_date}
public struct Placeholders: Sendable {
    public var systemVersion: String
    public var device: String
    public init(systemVersion: String = "", device: String = "") {
        self.systemVersion = systemVersion
        self.device = device
    }

    public static let names: [(key: String, title: String)] = [
        ("cur_date", "Current Date"), ("model_id", "Model ID"), ("model_name", "Model Name"),
        ("locale", "Locale"), ("timezone", "Timezone"), ("system_version", "System Version"),
        ("device_info", "Device Info"), ("nickname", "Nickname"), ("char", "Character Name"), ("user", "User Name"),
    ]

    static var locale: String { Locale.current.localizedString(forIdentifier: Locale.current.identifier) ?? "English" }

    func fill(_ text: String, _ model: Model, _ assistant: Assistant, _ nickname: String) -> String {
        guard text.contains("{") else { return text }
        let values: [String: String] = [
            "cur_date": Date.now.formatted(date: .abbreviated, time: .omitted),
            "model_id": model.slug, "model_name": model.name, "locale": Self.locale,
            "timezone": TimeZone.current.localizedName(for: .standard, locale: .current) ?? TimeZone.current.identifier,
            "system_version": systemVersion, "device_info": device,
            "nickname": nickname.nonBlank ?? "user", "user": nickname.nonBlank ?? "user",
            "char": assistant.name.nonBlank ?? "assistant",
        ]
        return values.reduce(text) { text, value in
            text.replacingOccurrences(of: "{{\(value.key)}}", with: value.value, options: .caseInsensitive)
                .replacingOccurrences(of: "{\(value.key)}", with: value.value, options: .caseInsensitive)
        }
    }
}

/// The message template: `{{ message }}` with the Pebble filters and `if` blocks people use for this
enum Template {
    static func render(_ template: String, _ values: [String: String]) -> String {
        if template.trimmed == "{{ message }}" || template.trimmed == "{{message}}" { return values["message"] ?? "" }
        var output = ""
        // Whether the current branch prints, and whether an earlier branch of the same `if` did
        var stack: [(on: Bool, taken: Bool)] = []
        var rest = template[...]
        while let match = rest.firstMatch(of: /\{\{-?\s*(.*?)\s*-?\}\}|\{%-?\s*(.*?)\s*-?%\}|\{#.*?#\}/.dotMatchesNewlines()) {
            let on = stack.allSatisfy(\.on)
            if on { output += rest[..<match.range.lowerBound] }
            rest = rest[match.range.upperBound...]
            if let expression = match.1 {
                if on { output += value(String(expression), values) }
            } else if let tag = match.2 {
                let words = tag.split(separator: " ", maxSplits: 1).map(String.init)
                let condition = words.count > 1 ? words[1] : ""
                switch words.first {
                case "if":
                    let yes = test(condition, values)
                    stack.append((yes, yes))
                case "elseif" where !stack.isEmpty:
                    let yes = !stack[stack.count - 1].taken && test(condition, values)
                    stack[stack.count - 1] = (yes, yes || stack[stack.count - 1].taken)
                case "else" where !stack.isEmpty: stack[stack.count - 1] = (!stack[stack.count - 1].taken, true)
                case "endif": _ = stack.popLast()
                default: break
                }
            }
        }
        if stack.allSatisfy(\.on) { output += rest }
        return output
    }

    private static func value(_ expression: String, _ values: [String: String]) -> String {
        let steps = expression.split(separator: "|").map(\.trimmed)
        guard let first = steps.first else { return "" }
        var result = first.hasPrefix("\"") || first.hasPrefix("'") ? String(first.dropFirst().dropLast()) : values[first] ?? ""
        for filter in steps.dropFirst() {
            switch filter {
            case "upper": result = result.uppercased()
            case "lower": result = result.lowercased()
            case "trim": result = result.trimmed
            case "capitalize": result = result.prefix(1).uppercased() + result.dropFirst()
            default: break
            }
        }
        return result
    }

    private static func test(_ condition: String, _ values: [String: String]) -> Bool {
        for (sign, equal) in [("==", true), ("!=", false)] {
            let sides = condition.components(separatedBy: sign)
            if sides.count == 2 { return (value(sides[0].trimmed, values) == value(sides[1].trimmed, values)) == equal }
        }
        if condition.hasPrefix("not ") { return value(String(condition.dropFirst(4)).trimmed, values).isEmpty }
        return !value(condition, values).isEmpty
    }
}

extension String {
    /// Runs the assistant's regex rules. Rules marked visual only change what is shown, never what is saved or sent.
    public func applying(_ rules: [RegexRule], to scope: RegexScope, visual: Bool) -> String {
        rules.reduce(self) { text, rule in
            guard rule.enabled, rule.visualOnly == visual, rule.scopes.contains(scope), !rule.find.isEmpty,
                  let regex = try? NSRegularExpression(pattern: rule.find) else { return text }
            let range = NSRange(text.startIndex..., in: text)
            return regex.stringByReplacingMatches(in: text, range: range, withTemplate: rule.replacement)
        }
    }
}

extension [Part] {
    /// Moves a leading <think> block, which some providers leave in the text, into a thinking part
    mutating func separateThinking(finished: Bool, startedAt: Date) {
        if contains(where: { $0.reasoning != nil }) { return }
        guard let index = firstIndex(where: { $0.text?.isBlank == false }), let text = self[index].text,
              let match = text.prefixMatch(of: /\s*<think>(.*?)(<\/think>|$)/.dotMatchesNewlines()) else { return }
        var reasoning = Reasoning(String(match.1).trimmed, createdAt: startedAt)
        if finished || !match.2.isEmpty { reasoning.finishedAt = .now }
        self[index].kind = .text(String(text[match.range.upperBound...]))
        insert(Part(.reasoning(reasoning)), at: index)
    }
}

extension [Message] {
    /// Starts at the last summary, then keeps to the assistant's message limit. The start moves in steps of half
    /// the limit, not one by one, because providers only cache requests that begin the same way as the one before.
    func limited(to limit: Int) -> [Message] {
        let first = lastIndex(where: \.isCheckpoint) ?? 0
        let recent = Array(self[Swift.min(first, count)...])
        guard limit > 0, recent.count > limit else { return recent }
        let keep = Swift.min(Swift.max(Int((Double(limit) * 0.5).rounded()), 1), limit)
        let stride = Swift.max(limit - keep, 1)
        var start = Swift.min(((recent.count - limit) / stride + 1) * stride, recent.count - 1)
        while start > 0, recent[start].role == .assistant, recent[start - 1].role == .assistant { start -= 1 }
        let kept = Array(recent[start...])
        return start > 0 && recent[0].isCheckpoint ? [recent[0]] + kept : kept
    }

    private static let continuation = """
        The conversation history before this point was replaced by the summary above. \
        If a task was in progress, continue it from where it left off: do not reply to the summary itself, \
        and do not ask the user to repeat anything.
        """

    /// Without this, a summary made in the middle of a reply reads like something the user sent
    func withContinuationHint() -> [Message] {
        guard let index = lastIndex(where: \.isCheckpoint),
              index + 1 >= count || self[index + 1].role != .user else { return self }
        var result = self
        result[index].parts.append(.text(Self.continuation))
        return result
    }

    /// Tells the model how much time passed before messages sent after a break
    func withTimeReminders(minutes: Int) -> [Message] {
        var result: [Message] = []
        for (index, message) in enumerated() {
            if message.role == .user {
                let gap = result.isEmpty || !self[..<index].contains { $0.role == .user }
                    ? nil : message.createdAt.timeIntervalSince(self[index - 1].createdAt)
                if gap.map({ $0 > Double(Swift.max(minutes, 1) * 60) }) ?? true {
                    result.append(Self.reminder(gap, message.createdAt))
                }
            }
            result.append(message)
        }
        return result
    }

    private static func reminder(_ gap: TimeInterval?, _ date: Date) -> Message {
        var text = "Current time: \(date.formatted(.dateTime.weekday(.wide))), \(DateText.local(date))"
        if let gap {
            let since = gap < 3600 ? "\(Int(gap) / 60) min" : gap < 86400 ? "\(Int(gap) / 3600) h" : "\(Int(gap) / 86400) d"
            text += " (\(since) since last message)"
        }
        return Message(id: "reminder", role: .user, parts: [.text("<time_reminder>\(text)</time_reminder>")], createdAt: date)
    }
}
