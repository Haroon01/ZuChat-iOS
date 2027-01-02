import Foundation

/// A tool the app runs when a model asks for it
public struct Tool: Sendable {
    public var name: String
    public var description: String
    /// JSON schema of the arguments
    public var schema: JSON
    /// Waits for the user to allow the call
    public var needsApproval: @Sendable (JSON) -> Bool
    public var run: @Sendable (JSON) async throws -> [Part]

    public init(
        name: String, description: String, schema: JSON,
        needsApproval: @escaping @Sendable (JSON) -> Bool = { _ in false },
        run: @escaping @Sendable (JSON) async throws -> [Part]
    ) {
        self.name = name
        self.description = description
        self.schema = schema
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
    /// Only for what is sent again, as it costs more the first time
    public var caching: Caching

    public init(
        model: Model, temperature: Double? = nil, topP: Double? = nil, maxTokens: Int? = nil,
        reasoning: ReasoningLevel = .auto, tools: [Tool] = [], sessionID: ID = newID(), streams: Bool = true, caching: Caching = .off
    ) {
        self.model = model
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
        self.reasoning = reasoning
        self.tools = tools
        self.sessionID = sessionID
        self.streams = streams
        self.caching = caching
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

/// Talks to OpenRouter
public struct Client: Sendable {
    var apiKey: String
    var transport: any Transport
    var media: MediaLoader

    public init(_ apiKey: String, transport: any Transport, media: @escaping MediaLoader = { Media(dataURL: $0) }) {
        self.apiKey = apiKey
        self.transport = transport
        self.media = media
    }

    /// Keys may be entered as a list separated by spaces, lines or commas; one is picked for each request
    private var key: String { apiKey.split { $0.isWhitespace || $0 == "," }.randomElement().map(String.init) ?? "" }

    func headers(session: ID? = nil) -> [String: String] {
        var headers = ["Authorization": "Bearer \(key)", "X-Title": "ZuChat"]
        headers["X-Session-ID"] = session
        return headers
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
        // An error can come with a 200 with an error as plain JSON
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
    /// Has something a model accepts
    var isSendable: Bool {
        parts.contains { part in
            if case .reasoning(let r) = part.kind { return !r.text.isBlank || part.metadata != nil }
            return part.isVisible
        }
    }
}
