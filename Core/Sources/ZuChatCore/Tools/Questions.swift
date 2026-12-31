import Foundation

public struct Question: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case text, single, multi }
    public var id: String
    public var text: String
    public var options: [String]
    public var kind: Kind
    /// Something else than the options can be written. Always, when there are none.
    public var isOpen: Bool

    public static func list(_ input: JSON) -> [Question] {
        var known = Set<String>()
        return (input["questions"].array ?? []).enumerated().map { index, item in
            var id = item["id"].content?.nonBlank ?? String(index)
            // Answers would take each other's place
            if !known.insert(id).inserted {
                id += "-\(index)"
                known.insert(id)
            }
            var seen = Set<String>()
            let options = (item["options"].array ?? []).compactMap { $0.content?.trimmed.nonBlank }.filter { seen.insert($0).inserted }
            var kind = Kind(rawValue: item["selection_type"].string ?? "") ?? .text
            // Options without a type are there to choose from
            if options.isEmpty { kind = .text } else if kind == .text { kind = .single }
            return Question(id: id, text: item["question"].string ?? "", options: options, kind: kind, isOpen: options.isEmpty || item["allow_other"].bool != false)
        }
    }
}

/// The questions of an assistant as cards, one at a time, and what was answered so far. After the last one comes a card with all answers.
public struct QuestionCards: Sendable, Equatable {
    public let questions: [Question]
    /// The card on top. The one after the last question shows all answers.
    public private(set) var step = 0
    private var picked: [ID: [String]] = [:]
    private var typed: [ID: String] = [:]
    /// Those that take a typed answer besides the options
    private var writing: Set<ID> = []
    private var skipped: Set<ID> = []
    /// Back at one question to change its answer
    private var isChanging = false

    public init(_ input: JSON) { questions = Question.list(input) }

    public var question: Question? { questions.indices.contains(step) ? questions[step] : nil }
    public var isAtEnd: Bool { step >= questions.count }

    // MARK: Answers

    public func isPicked(_ option: String, _ question: Question) -> Bool { picked[question.id]?.contains(option) == true }
    public func showsField(_ question: Question) -> Bool { question.options.isEmpty || writing.contains(question.id) }
    public func isSkipped(_ question: Question) -> Bool { answer(question) == nil }

    public func text(_ question: Question) -> String { typed[question.id] ?? "" }
    public mutating func write(_ text: String, _ question: Question) {
        typed[question.id] = text
        if !text.isBlank { skipped.remove(question.id) }
    }

    /// nil when there is none, or when the question was skipped
    public func answer(_ question: Question) -> String? {
        guard !skipped.contains(question.id) else { return nil }
        let own = showsField(question) ? typed[question.id]?.trimmed.nonBlank : nil
        // In the order of the options, not in the one they were tapped in
        let chosen = question.options.filter { isPicked($0, question) }
        return (chosen + [own].compactMap(\.self)).joined(separator: ", ").nonBlank
    }

    /// A single choice goes on by itself, unless something can still be written
    public mutating func pick(_ option: String, _ question: Question) {
        skipped.remove(question.id)
        if question.kind == .multi {
            if isPicked(option, question) { picked[question.id]?.removeAll { $0 == option } } else { picked[question.id, default: []].append(option) }
        } else {
            picked[question.id] = [option]
            writing.remove(question.id)
            next()
        }
    }

    /// "Something else…"
    public mutating func writeOther(_ question: Question) {
        skipped.remove(question.id)
        if writing.contains(question.id) { writing.remove(question.id) } else {
            writing.insert(question.id)
            if question.kind != .multi { picked[question.id] = nil }
        }
    }

    // MARK: Moving

    /// Goes on by a button: where a tap on an option does not, and where there is an answer already
    public func canGoOn(_ question: Question) -> Bool { answer(question) != nil }
    public func needsNext(_ question: Question) -> Bool { question.kind != .single || showsField(question) || answer(question) != nil }

    public mutating func next() {
        step = isChanging ? questions.count : min(step + 1, questions.count)
        isChanging = false
    }

    public mutating func back() {
        step = max(0, step - 1)
        isChanging = false
    }

    public mutating func skip() {
        guard let question else { return }
        skipped.insert(question.id)
        next()
    }

    /// From the last card back to one question, and then to the last card again
    public mutating func change(_ question: Question) {
        guard let index = questions.firstIndex(of: question) else { return }
        step = index
        isChanging = true
    }

    // MARK: Sending

    /// What the assistant gets
    public var result: String {
        var answers: [String: JSON] = [:]
        for question in questions { if let answer = answer(question) { answers[question.id] = .string(answer) } }
        var result: [String: JSON] = ["answers": .object(answers)]
        let left = questions.filter(isSkipped).map { JSON.string($0.id) }
        if !left.isEmpty { result["skipped"] = .array(left) }
        return JSON.object(result).text
    }

    /// What was answered to a question, out of what was sent. nil when it was skipped.
    public static func answer(_ question: Question, in result: String) -> String? {
        guard let json = try? JSON(parsing: result) else { return result }
        if let answer = json["answers"][question.id].content { return answer }
        return json["skipped"].array?.contains(.string(question.id)) == true ? nil : result
    }
}
