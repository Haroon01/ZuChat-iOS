import Foundation

/// A tool the app runs when a model asks for it
public struct Tool: Sendable {
    public var name: String
    public var description: String
    /// JSON schema of the arguments
    public var schema: JSON
    public var prompt: @Sendable ([Message]) -> String
    public var needsApproval: @Sendable (JSON) -> Bool
    public var run: @Sendable (JSON) async throws -> [Part]

    public init(
        _ name: String, _ description: String, properties: [String: JSON] = [:], required: [String] = [],
        prompt: @escaping @Sendable ([Message]) -> String = { _ in "" },
        needsApproval: @escaping @Sendable (JSON) -> Bool = { _ in false },
        run: @escaping @Sendable (JSON) async throws -> [Part]
    ) {
        self.name = name
        self.description = description
        schema = ["type": "object", "properties": .object(properties)]
        if !required.isEmpty { schema.set("required", required.field) }
        self.prompt = prompt
        self.needsApproval = needsApproval
        self.run = run
    }
}

public struct Parameters: Sendable {
    public var model: Model
    public var temperature: Double?
    public var topP: Double?
    public var maxTokens: Int?
    public var reasoning: ReasoningLevel
    public var tools: [Tool]
    public var sessionID: ID
    public var streams: Bool

    public init(
        model: Model, temperature: Double? = nil, topP: Double? = nil, maxTokens: Int? = nil,
        reasoning: ReasoningLevel = .auto, tools: [Tool] = [], sessionID: ID = newID(), streams: Bool = true
    ) {
        self.model = model
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
        self.reasoning = reasoning
        self.tools = tools
        self.sessionID = sessionID
        self.streams = streams
    }

    var usableTools: [Tool] { model.can(.tool) ? tools : [] }
}

public struct Media: Sendable {
    public var mime: String
    public var base64: String
    public init(mime: String, base64: String) {
        self.mime = mime
        self.base64 = base64
    }
    var dataURL: String { "data:\(mime);base64,\(base64)" }

    /// Reads a `data:` address
    public init?(dataURL: String) {
        guard dataURL.hasPrefix("data:"), let comma = dataURL.firstIndex(of: ",") else { return nil }
        let head = dataURL.dropFirst(5).prefix { $0 != ";" && $0 != "," }
        self.init(mime: String(head), base64: String(dataURL[dataURL.index(after: comma)...]))
    }
}

/// Reads an attachment; nil when the file is gone
public typealias MediaLoader = @Sendable (String) -> Media?

/// Talks to one provider
public struct Client: Sendable {
    public var provider: Provider
    var transport: any Transport
    var media: MediaLoader

    public init(_ provider: Provider, transport: any Transport, media: @escaping MediaLoader = { Media(dataURL: $0) }) {
        self.provider = provider
        self.transport = transport
        self.media = media
    }

    /// Keys may be entered as a list separated by spaces, lines or commas; one is picked for each request
    var key: String {
        provider.apiKey.split { $0.isWhitespace || $0 == "," }.randomElement().map(String.init) ?? ""
    }

    func headers(session: ID? = nil) -> [String: String] {
        var headers: [String: String] = [:]
        switch provider.kind {
        case .claude:
            headers["x-api-key"] = key
            headers["anthropic-version"] = "2023-06-01"
        case .google: if !provider.vertex { headers["x-goog-api-key"] = key }
        default: headers["Authorization"] = "Bearer \(key)"
        }
        if provider.host == "openrouter.ai" { headers["X-Title"] = "ZuChat" }
        if let session { headers["X-Session-ID"] = session }
        return headers
    }

    /// Sends the messages; `update` is called with the reply so far. Returns the finished reply.
    public func reply(
        to messages: [Message], _ parameters: Parameters, update: (Reply) async -> Void = { _ in }
    ) async throws -> Reply {
        switch provider.kind {
        case .openai where provider.usesResponses: try await responses(messages, parameters, update)
        case .openai: try await chatCompletions(messages, parameters, update)
        case .claude: try await claude(messages, parameters, update)
        case .google: try await google(messages, parameters, update)
        case .account: throw APIError("\(provider.name) needs an account sign-in, which this app does not support")
        }
    }

    /// Runs a stream through a decoder. `decode` returns true at the end of the reply.
    func stream(
        _ request: HTTPRequest, _ update: (Reply) async -> Void,
        decode: (ServerEvent, inout Reply) throws -> Bool
    ) async throws -> Reply {
        var reply = Reply()
        let (lines, response) = try await transport.lines(request)
        var parser = ServerEventParser()
        var other: [String] = []
        for try await line in lines {
            if response.isSuccess, let event = parser.accept(line) {
                let done = try decode(event, &reply)
                await update(reply)
                if done { break }
            } else if !response.isSuccess || line.hasPrefix("{") {
                other.append(line)
            }
        }
        // A cancelled stream ends quietly; without this it would look finished
        try Task.checkCancellation()
        let body = Data(other.joined(separator: "\n").utf8)
        guard response.isSuccess else { throw APIError(response: response, body: body) }
        if let event = parser.flush() { _ = try decode(event, &reply) }
        // Some gateways answer 200 with an error as plain JSON
        if reply.parts.isEmpty, let json = try? JSON(parsing: body), !json["error"].isNull { throw APIError(json: json) }
        reply.finish()
        await update(reply)
        return reply
    }
}

/// Text and attachments between tool calls, so each batch of calls is directly followed by its results
enum PartGroup {
    case content([Part])
    case tools([Part])

    static func split(_ parts: [Part]) -> [PartGroup] {
        var groups: [PartGroup] = []
        for part in parts {
            if part.tool?.isExecuted == true {
                if case .tools(let tools) = groups.last { groups[groups.count - 1] = .tools(tools + [part]) }
                else { groups.append(.tools([part])) }
            } else {
                if case .content(let content) = groups.last { groups[groups.count - 1] = .content(content + [part]) }
                else { groups.append(.content([part])) }
            }
        }
        return groups
    }
}

extension Message {
    /// Has something a provider accepts
    var isSendable: Bool {
        parts.contains { part in
            if case .reasoning(let r) = part.kind { return !r.text.isBlank || part.metadata != nil }
            return part.isVisible
        }
    }
}
