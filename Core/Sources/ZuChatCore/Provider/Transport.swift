import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPRequest: Sendable {
    public var url: String
    public var method = "GET"
    public var headers: [String: String] = [:]
    public var body: JSON?
    /// In seconds. Models that think can be silent for minutes.
    public var timeout = 600.0

    public init(_ url: String, headers: [String: String] = [:], body: JSON? = nil) {
        self.url = url
        self.headers = headers
        self.body = body
        if body != nil { method = "POST" }
    }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    public var headers: [String: String]
    public init(status: Int, headers: [String: String] = [:]) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.lowercased(), $1) }, uniquingKeysWith: { $1 })
    }
    public var isSuccess: Bool { (200..<300).contains(status) }
}

/// Sends requests; tests replace it with recorded replies
public protocol Transport: Sendable {
    func send(_ request: HTTPRequest) async throws -> (Data, HTTPResponse)
    /// The response as lines, without the line breaks but including empty lines
    func lines(_ request: HTTPRequest) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponse)
}

public struct APIError: LocalizedError, Sendable, Equatable {
    public var message: String
    public var status: Int?
    /// How long the server asks to wait
    public var retryAfter: Double?
    /// Where OpenRouter says the limit comes from
    public var limitSource: String?
    public init(_ message: String, status: Int? = nil, retryAfter: Double? = nil, limitSource: String? = nil) {
        self.message = message
        self.status = status
        self.retryAfter = retryAfter
        self.limitSource = limitSource
    }
    public var errorDescription: String? { message }

    /// The readable message inside an error object, wherever it is
    public init(json: JSON) {
        switch json {
        case .object(let object):
            if let inner = ["error", "detail", "message", "description"].lazy.compactMap({ object[$0] })
                .first(where: { !$0.isNull }) {
                self.init(json: inner)
            } else {
                self.init(json.text)
            }
        case .array(let array): self.init(json: array.first ?? "Unknown error")
        default: self.init(json.content ?? "Unknown error")
        }
    }

    init(response: HTTPResponse, body: Data) {
        let json = try? JSON(parsing: body)
        if let json, json.object != nil || json.array != nil {
            self.init(json: json)
            limitSource = json["error"]["metadata"]["limit_source"].string
            // OpenRouter hides the upstream provider's own words in the metadata
            if let raw = json["error"]["metadata"]["raw"].string?.nonBlank {
                message += "\n" + ((try? JSON(parsing: raw)).map { APIError(json: $0).message } ?? String(raw.prefix(500)))
            }
        } else {
            let text = String(decoding: body, as: UTF8.self).trimmed.prefix(500)
            self.init("HTTP \(response.status)" + (text.isEmpty ? "" : ": \(text)"))
        }
        status = response.status
        retryAfter = response.headers["retry-after"].flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
    }
}

extension HTTPRequest {
    var urlRequest: URLRequest {
        get throws {
            guard let url = URL(string: url.trimmed), url.host() != nil else { throw APIError("Invalid address: \(url)") }
            var request = URLRequest(url: url, timeoutInterval: timeout)
            request.httpMethod = method
            for (name, value) in headers where !name.isBlank { request.setValue(value, forHTTPHeaderField: name) }
            if let body {
                request.httpBody = body.data
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            return request
        }
    }
}

public struct URLSessionTransport: Transport {
    let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 600
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    private func response(_ response: URLResponse) -> HTTPResponse {
        guard let http = response as? HTTPURLResponse else { return HTTPResponse(status: 0) }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields { headers["\(name)"] = "\(value)" }
        return HTTPResponse(status: http.statusCode, headers: headers)
    }

    public func send(_ request: HTTPRequest) async throws -> (Data, HTTPResponse) {
        let (data, response) = try await session.data(for: request.urlRequest)
        return (data, self.response(response))
    }

    public func lines(_ request: HTTPRequest) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponse) {
        #if canImport(FoundationNetworking)
        // Linux only runs the tests, which do not stream over the network
        let (data, response) = try await send(request)
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        return (AsyncThrowingStream { c in lines.forEach { c.yield(String($0)) }; c.finish() }, response)
        #else
        var urlRequest = try request.urlRequest
        // Compressed replies can be held back until there is enough to unpack
        urlRequest.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: urlRequest)
        let stream = AsyncThrowingStream<String, Error> { continuation in
            let task = Task {
                do {
                    var line: [UInt8] = []
                    // Not `bytes.lines`: it swallows the empty lines that end an event
                    for try await byte in bytes {
                        if byte == 10 {
                            if line.last == 13 { line.removeLast() }
                            continuation.yield(String(decoding: line, as: UTF8.self))
                            line.removeAll(keepingCapacity: true)
                        } else {
                            line.append(byte)
                        }
                    }
                    if !line.isEmpty { continuation.yield(String(decoding: line, as: UTF8.self)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return (stream, self.response(response))
        #endif
    }
}

/// One server-sent event
struct ServerEvent: Sendable {
    var name: String?
    var data: String
}

struct ServerEventParser {
    private var name: String?
    private var data: [Substring] = []

    /// Returns an event when `line` completes one
    mutating func accept(_ line: String) -> ServerEvent? {
        if line.isEmpty { return flush() }
        if line.hasPrefix(":") { return nil }
        let halves = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        var value = halves.count > 1 ? halves[1] : ""
        if value.hasPrefix(" ") { value.removeFirst() }
        switch halves[0] {
        case "event": name = String(value)
        case "data": data.append(value)
        default: break
        }
        return nil
    }

    mutating func flush() -> ServerEvent? {
        defer { name = nil; data = [] }
        return data.isEmpty ? nil : ServerEvent(name: name, data: data.joined(separator: "\n"))
    }
}

extension Transport {
    /// Reads a JSON reply, or throws the error it describes
    func json(_ request: HTTPRequest) async throws -> JSON {
        let (data, response) = try await send(request)
        guard response.isSuccess else { throw APIError(response: response, body: data) }
        do { return try JSON(parsing: data) } catch {
            throw APIError("Unexpected reply: \(String(decoding: data.prefix(200), as: UTF8.self))", status: response.status)
        }
    }
}
