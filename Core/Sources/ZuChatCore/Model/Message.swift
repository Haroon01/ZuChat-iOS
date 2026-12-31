import Foundation

public enum Role: String, Sendable { case system, user, assistant, tool }

public enum Approval: Sendable, Hashable, JSONConvertible {
    case auto, pending, approved
    case denied(String)
    case answered(String)

    public init(json: JSON) {
        switch json["type"].string {
        case "pending": self = .pending
        case "approved": self = .approved
        case "denied": self = .denied(json["reason"].string ?? "")
        case "answered": self = .answered(json["answer"].string ?? "")
        default: self = .auto
        }
    }

    public var json: JSON {
        switch self {
        case .auto: ["type": "auto"]
        case .pending: ["type": "pending"]
        case .approved: ["type": "approved"]
        case .denied(let reason): ["type": "denied", "reason": .string(reason)]
        case .answered(let answer): ["type": "answered", "answer": .string(answer)]
        }
    }
}

public struct Reasoning: Sendable, Hashable {
    public var text: String
    public var createdAt: Date
    public var finishedAt: Date?
    /// A summary written by the provider instead of the thinking itself
    public var isSummary: Bool
    public init(_ text: String, createdAt: Date = .now, finishedAt: Date? = nil, isSummary: Bool = false) {
        self.text = text
        self.createdAt = createdAt
        self.finishedAt = finishedAt
        self.isSummary = isSummary
    }
}

public struct ToolCall: Sendable, Hashable {
    public var id: String
    public var name: String
    public var input: String
    public var output: [Part]
    public var approval: Approval
    public var startedAt: Date?
    public var finishedAt: Date?

    public init(id: String, name: String, input: String = "", output: [Part] = [], approval: Approval = .auto) {
        self.id = id
        self.name = name
        self.input = input
        self.output = output
        self.approval = approval
    }

    public var isExecuted: Bool { !output.isEmpty }
    public var isPending: Bool { !isExecuted && approval == .pending }
    /// Input cut off by an interrupted stream reads as an empty object
    public var arguments: JSON { (try? JSON(parsing: input.isBlank ? "{}" : input)) ?? [:] }
    public var outputText: String { output.compactMap(\.text).joined(separator: "\n") }
}

/// A tool the provider ran on its own server, such as web search
public struct ServerTool: Sendable, Hashable {
    public var id: String
    public var name: String
    public var input: JSON
    public var output: JSON
    public var status: String
    public var isFinished: Bool { status != "in_progress" }

    public init(id: String, name: String, input: JSON = .null, output: JSON = .null, status: String = "in_progress") {
        self.id = id
        self.name = name
        self.input = input
        self.output = output
        self.status = status
    }
}

/// One piece of a message. `metadata` is provider data that must be sent back unchanged.
public struct Part: Sendable, Hashable {
    public indirect enum Kind: Sendable, Hashable {
        case text(String)
        case image(String)
        case video(String)
        case audio(String)
        case document(url: String, name: String, mime: String)
        case reasoning(Reasoning)
        case tool(ToolCall)
        case serverTool(ServerTool)
        case notice(title: String, text: String)
    }

    public var kind: Kind
    public var metadata: [String: JSON]?

    public init(_ kind: Kind, metadata: [String: JSON]? = nil) {
        self.kind = kind
        self.metadata = metadata
    }

    public static func text(_ text: String) -> Part { Part(.text(text)) }
    public static func image(_ url: String) -> Part { Part(.image(url)) }

    public var text: String? { if case .text(let t) = kind { t } else { nil } }
    public var tool: ToolCall? { if case .tool(let t) = kind { t } else { nil } }
    public var serverTool: ServerTool? { if case .serverTool(let t) = kind { t } else { nil } }
    public var reasoning: Reasoning? { if case .reasoning(let r) = kind { r } else { nil } }
    public var imageURL: String? { if case .image(let u) = kind { u } else { nil } }

    /// The file or link this part points to
    public var url: String? {
        get {
            switch kind {
            case .image(let u), .video(let u), .audio(let u), .document(let u, _, _): u
            default: nil
            }
        }
        set {
            guard let newValue else { return }
            switch kind {
            case .image: kind = .image(newValue)
            case .video: kind = .video(newValue)
            case .audio: kind = .audio(newValue)
            case .document(_, let name, let mime): kind = .document(url: newValue, name: name, mime: mime)
            default: break
            }
        }
    }

    /// Something the user typed or attached
    public var isUserContent: Bool {
        if let text { return !text.isBlank }
        return !(url ?? "").isBlank
    }

    public var isVisible: Bool {
        switch kind {
        case .reasoning(let r): !r.text.isBlank
        case .tool, .serverTool, .notice: true
        default: isUserContent
        }
    }
}

extension Part: JSONConvertible {
    public init(json: JSON) {
        let url = json["url"].string ?? ""
        let kind: Kind
        switch json["type"].string {
        case "image": kind = .image(url)
        case "video": kind = .video(url)
        case "audio": kind = .audio(url)
        case "document":
            kind = .document(url: url, name: json["fileName"].string ?? "", mime: json["mime"].string ?? "text/*")
        case "reasoning":
            kind = .reasoning(Reasoning(
                json["reasoning"].string ?? "",
                createdAt: DateText.parse(json["createdAt"].string) ?? .distantPast,
                finishedAt: DateText.parse(json["finishedAt"].string),
                isSummary: json["reasoningType"].string == "summary_text"
            ))
        case "tool", "tool_call":
            var tool = ToolCall(
                id: json["toolCallId"].string ?? "",
                name: json["toolName"].string ?? "",
                input: json["input"].string ?? json["arguments"].string ?? "",
                output: [Part](json: json["output"]),
                approval: Approval(json: json["approvalState"])
            )
            tool.startedAt = DateText.parse(json["startedAt"].string)
            tool.finishedAt = DateText.parse(json["finishedAt"].string)
            kind = .tool(tool)
        case "server_tool":
            kind = .serverTool(ServerTool(
                id: json["toolCallId"].string ?? "",
                name: json["toolName"].string ?? "",
                input: json["input"],
                output: json["output"],
                status: json["status"].string ?? "completed"
            ))
        case "notice": kind = .notice(title: json["title"].string ?? "", text: json["text"].string ?? "")
        default: kind = .text(json["text"].string ?? "")
        }
        self.init(kind, metadata: json["metadata"].object)
    }

    public var json: JSON {
        var fields: [String: JSON] = [:]
        switch kind {
        case .text(let t): fields = ["type": "text", "text": .string(t)]
        case .image(let u): fields = ["type": "image", "url": .string(u)]
        case .video(let u): fields = ["type": "video", "url": .string(u)]
        case .audio(let u): fields = ["type": "audio", "url": .string(u)]
        case .document(let u, let name, let mime):
            fields = ["type": "document", "url": .string(u), "fileName": .string(name), "mime": .string(mime)]
        case .reasoning(let r):
            fields = [
                "type": "reasoning",
                "reasoning": .string(r.text),
                "createdAt": .string(DateText.moment(r.createdAt)),
                // Written even when empty: on Android a missing value means finished
                "finishedAt": r.finishedAt.map { .string(DateText.moment($0)) } ?? .null,
                "reasoningType": .string(r.isSummary ? "summary_text" : "reasoning_text"),
            ]
        case .tool(let t):
            fields = [
                "type": "tool", "toolCallId": .string(t.id), "toolName": .string(t.name), "input": .string(t.input),
                "output": t.output.json, "approvalState": t.approval.json,
            ]
            fields["startedAt"] = t.startedAt.map { .string(DateText.moment($0)) }
            fields["finishedAt"] = t.finishedAt.map { .string(DateText.moment($0)) }
        case .serverTool(let t):
            fields = [
                "type": "server_tool", "toolCallId": .string(t.id), "toolName": .string(t.name),
                "input": t.input, "output": t.output, "status": .string(t.status),
            ]
        case .notice(let title, let text):
            fields = ["type": "notice", "title": .string(title), "text": .string(text)]
        }
        if let metadata { fields["metadata"] = .object(metadata) }
        return .object(fields)
    }
}

public struct Usage: Sendable, Hashable, JSONConvertible {
    public var prompt: Int
    public var completion: Int
    public var cached: Int
    /// In US dollars, if the provider says so
    public var cost: Double?
    public var total: Int { prompt + completion }

    public init(prompt: Int = 0, completion: Int = 0, cached: Int = 0, cost: Double? = nil) {
        self.cost = cost
        self.prompt = prompt
        self.completion = completion
        self.cached = cached
    }

    public init(json: JSON) {
        self.init(
            prompt: json["promptTokens"].int ?? 0,
            completion: json["completionTokens"].int ?? 0,
            cached: json["cachedTokens"].int ?? 0,
            cost: json["cost"].double
        )
    }

    public var json: JSON {
        var json: JSON = [
            "promptTokens": .int(prompt), "completionTokens": .int(completion),
            "cachedTokens": .int(cached), "totalTokens": .int(total),
        ]
        if let cost { json.set("cost", .double(cost)) }
        return json
    }

    /// Snapshots within one request: the latest value above zero wins
    public func updated(with other: Usage) -> Usage {
        Usage(
            prompt: other.prompt > 0 ? other.prompt : prompt,
            completion: other.completion > 0 ? other.completion : completion,
            cached: other.cached > 0 ? other.cached : cached,
            cost: other.cost ?? cost
        )
    }

    public static func + (a: Usage, b: Usage) -> Usage {
        Usage(
            prompt: a.prompt + b.prompt, completion: a.completion + b.completion, cached: a.cached + b.cached,
            cost: a.cost == nil && b.cost == nil ? nil : (a.cost ?? 0) + (b.cost ?? 0)
        )
    }
}

public struct Citation: Sendable, Hashable, JSONConvertible {
    public var title: String
    public var url: String
    public init(title: String, url: String) {
        self.title = title
        self.url = url
    }
    public init(json: JSON) { self.init(title: json["title"].string ?? "", url: json["url"].string ?? "") }
    public var json: JSON { ["type": "url_citation", "title": .string(title), "url": .string(url)] }
}

public struct Message: Sendable, Hashable, Identifiable, JSONConvertible {
    public var id: ID
    public var role: Role
    public var parts: [Part]
    public var citations: [Citation] = []
    public var createdAt: Date
    public var finishedAt: Date?
    public var modelID: ID?
    /// The model's own id and name, kept for when it is deleted from the provider
    public var modelSlug: String?
    public var modelName: String?
    /// Total over all requests of this message; `lastUsage` is the last request alone
    public var usage: Usage?
    public var lastUsage: Usage?
    public var generationMillis: Int?
    public var stepCount: Int?
    /// How the last request began, for the next one to begin the same way
    public var request: Request?
    /// Summarises everything before it; requests start from the last one
    public var isCheckpoint = false
    /// Ended at the length limit of the model, so there is more to say
    public var isCutOff = false

    public struct Request: Sendable, Hashable {
        /// The first message in it
        public var first: ID
        /// The context window at that time
        public var window: Int
        /// The size that was guessed, in tokens; `lastUsage` has the real one
        public var estimate: Int
    }

    public init(id: ID = newID(), role: Role, parts: [Part], createdAt: Date = .now, modelID: ID? = nil) {
        self.id = id
        self.role = role
        self.parts = parts
        self.createdAt = createdAt
        self.modelID = modelID
    }

    public static func user(_ text: String) -> Message { Message(role: .user, parts: [.text(text)]) }
    public static func system(_ text: String) -> Message { Message(role: .system, parts: [.text(text)]) }
    public static func assistant(_ text: String) -> Message { Message(role: .assistant, parts: [.text(text)]) }

    public init(json: JSON) {
        self.init(
            id: json["id"].string ?? newID(),
            role: Role(rawValue: json["role"].string?.lowercased() ?? "") ?? .user,
            parts: [Part](json: json["parts"]),
            createdAt: DateText.parse(json["createdAt"].string) ?? .distantPast,
            modelID: json["modelId"].string
        )
        citations = [Citation](json: json["annotations"])
        finishedAt = DateText.parse(json["finishedAt"].string)
        modelSlug = json["modelSnapshot"]["modelId"].string
        modelName = json["modelSnapshot"]["displayName"].string
        usage = json["usage"].isNull ? nil : Usage(json: json["usage"])
        lastUsage = json["lastUsage"].isNull ? nil : Usage(json: json["lastUsage"])
        generationMillis = json["generationTimeMs"].int
        stepCount = json["stepCount"].int
        isCheckpoint = json["isContextCheckpoint"].bool ?? false
        isCutOff = json["iosCutOff"].bool ?? false
        let request = json["iosRequest"]
        if let first = request["first"].string, let window = request["window"].int, let estimate = request["estimate"].int {
            self.request = Request(first: first, window: window, estimate: estimate)
        }
    }

    public var json: JSON {
        JSON.fields([
            "id": .string(id), "role": .string(role.rawValue), "parts": parts.json,
            "annotations": citations.json,
            "createdAt": .string(DateText.local(createdAt)),
            "finishedAt": finishedAt.map { .string(DateText.local($0)) },
            "modelId": modelID.json,
            "modelSnapshot": modelSlug.map { ["modelId": .string($0), "displayName": .string(modelName ?? $0)] },
            "usage": usage?.json, "lastUsage": lastUsage?.json,
            "generationTimeMs": generationMillis.json, "stepCount": stepCount.json,
            "isContextCheckpoint": .bool(isCheckpoint), "iosCutOff": isCutOff ? true : nil,
            "iosRequest": request.map { ["first": .string($0.first), "window": .int($0.window), "estimate": .int($0.estimate)] },
        ])
    }

    public var text: String { parts.compactMap(\.text).joined(separator: "\n") }
    public var tools: [ToolCall] { parts.compactMap(\.tool) }
    public var isEmpty: Bool { !parts.contains(where: \.isVisible) }
    public var contextTokens: Int? { (lastUsage ?? usage)?.total }

    public mutating func finishReasoning(at date: Date = .now) {
        for i in parts.indices {
            if case .reasoning(var r) = parts[i].kind, r.finishedAt == nil {
                r.finishedAt = date
                parts[i].kind = .reasoning(r)
            }
        }
    }

    /// Adds what a request brought. After a reply that was cut off it goes on in the same text, with the thinking about it in front.
    mutating func add(_ new: [Part]) {
        guard let index = parts.indices.last, case .text(let old) = parts[index].kind else { return parts += new }
        let thinking = new.prefix { $0.reasoning != nil }
        var rest = new.dropFirst(thinking.count)
        if let more = rest.first?.text {
            parts[index].kind = .text(old + more)
            rest = rest.dropFirst()
        }
        parts.insert(contentsOf: thinking, at: index)
        parts += rest
    }

    /// Thinking without an answer after it cannot be sent back
    mutating func dropLastThinking() {
        while parts.last?.reasoning != nil { parts.removeLast() }
    }

    public mutating func updateTool(_ id: String, _ change: (inout ToolCall) -> Void) {
        for i in parts.indices {
            if case .tool(var tool) = parts[i].kind, tool.id == id {
                change(&tool)
                parts[i].kind = .tool(tool)
            }
        }
    }
}

// MARK: - Editing

extension Message {
    /// The text shown for editing: the last one, as parts before it may belong to earlier steps
    public var editableText: String { parts.last { $0.text != nil }?.text ?? "" }

    public var attachments: [Part] { parts.filter { $0.url != nil } }

    /// Thinking can only be changed in simple messages and without a signature, which would no longer match
    public var editableReasoning: String? {
        guard parts.allSatisfy({ $0.text != nil || $0.reasoning != nil }) else { return nil }
        let found = parts.filter { $0.reasoning != nil }
        return found.count == 1 && found[0].metadata?.isEmpty != false ? found[0].reasoning?.text : nil
    }

    /// The parts after editing. What cannot be edited keeps its place, new attachments go last.
    public func edited(text: String, attachments: [Part], reasoning: String? = nil) -> [Part] {
        let last = parts.lastIndex { $0.text != nil }
        var rest = attachments
        var result: [Part] = []
        for (index, part) in parts.enumerated() {
            if index == last {
                var part = part
                part.kind = .text(text)
                if !text.isBlank { result.append(part) }
            } else if part.url != nil {
                if let kept = rest.firstIndex(of: part) { result.append(rest.remove(at: kept)) }
            } else if var thought = part.reasoning, editableReasoning != nil, let reasoning {
                var part = part
                thought.text = reasoning
                part.kind = .reasoning(thought)
                if !reasoning.isBlank { result.append(part) }
            } else if part.text?.isBlank != true {
                result.append(part)
            }
        }
        if last == nil, !text.isBlank { result.insert(.text(text), at: 0) }
        return result + rest
    }
}
