import Foundation
import Testing
@testable import ZuChatCore

/// Answers requests from a list and remembers what was sent
final class FakeTransport: Transport, @unchecked Sendable {
    enum Answer { case lines([String]), json(JSON), failure(any Error), status(Int, JSON, [String: String]), hang }
    private let lock = NSLock()
    private var answers: [Answer]
    private var sent: [HTTPRequest] = []
    var requests: [HTTPRequest] { lock.withLock { sent } }

    init(_ answers: [Answer] = []) { self.answers = answers }
    func add(_ new: Answer...) { lock.withLock { answers += new } }

    private func next(_ request: HTTPRequest) -> Answer {
        lock.withLock {
            sent.append(request)
            return answers.isEmpty ? .failure(APIError("No answer left for \(request.url)")) : answers.removeFirst()
        }
    }

    func send(_ request: HTTPRequest) async throws -> (Data, HTTPResponse) {
        switch next(request) {
        case .json(let json): return (json.data, HTTPResponse(status: 200))
        case .status(let code, let json, let headers): return (json.data, HTTPResponse(status: code, headers: headers))
        case .failure(let error): throw error
        case .lines, .hang: throw APIError("Expected a plain request")
        }
    }

    func lines(_ request: HTTPRequest) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponse) {
        func stream(_ lines: [String]) -> AsyncThrowingStream<String, Error> {
            AsyncThrowingStream { c in
                lines.forEach { c.yield($0) }
                c.finish()
            }
        }
        switch next(request) {
        case .lines(let lines): return (stream(lines), HTTPResponse(status: 200))
        case .json(let json): return (stream([json.text]), HTTPResponse(status: 200))
        case .status(let code, let json, let headers): return (stream([json.text]), HTTPResponse(status: code, headers: headers))
        case .failure(let error): throw error
        case .hang: return (AsyncThrowingStream { c in c.yield(chunk("Half")); c.yield("") }, HTTPResponse(status: 200))
        }
    }
}

/// One line of an OpenRouter stream
func chunk(_ text: String) -> String { "data: " + js(["choices": [["delta": ["content": .string(text)]]]]).text }

func say(_ words: String..., prompt: Int = 10, completion: Int = 5) -> FakeTransport.Answer {
    .lines(words.flatMap { [chunk($0), ""] } + [
        "data: " + js([
            "choices": [["delta": [:], "finish_reason": "stop"]],
            "usage": ["prompt_tokens": .int(prompt), "completion_tokens": .int(completion), "prompt_tokens_details": ["cached_tokens": 4]],
        ]).text, "", "data: [DONE]", "",
    ])
}

func call(_ name: String, _ input: JSON, id: String = "call-1") -> FakeTransport.Answer {
    let text = input.text
    let half = text.index(text.startIndex, offsetBy: text.count / 2)
    func delta(_ call: JSON) -> [String] { ["data: " + js(["choices": [["delta": ["tool_calls": [call]]]]]).text, ""] }
    return .lines(
        delta(["index": 0, "id": .string(id), "function": ["name": .string(name), "arguments": .string(String(text[..<half]))]])
            + delta(["index": 0, "function": ["arguments": .string(String(text[half...]))]])
            + ["data: " + js(["choices": [["delta": [:], "finish_reason": "tool_calls"]], "usage": ["prompt_tokens": 20, "completion_tokens": 7]]).text, "", "data: [DONE]", ""]
    )
}

func events(_ items: [JSON]) -> FakeTransport.Answer {
    .lines(items.flatMap { ["event: \($0["type"].string ?? "message")", "data: \($0.text)", ""] })
}

func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "zuchat-test-\(newID())") }

func testModel(_ slug: String = "test/model", abilities: [Ability] = [.tool, .reasoning]) -> Model {
    var model = Model(slug: slug, name: "Test Model")
    model.abilities = abilities
    model.input = [.text, .image]
    return model
}

/// Settings with OpenRouter ready to use
func testSettings(_ model: Model = testModel()) -> Settings {
    var settings = Settings()
    var provider = settings.providers[0]
    provider.apiKey = "test-key"
    provider.enabled = true
    provider.models = [model]
    settings.update(provider)
    settings.chatModelID = model.id
    settings.fastModelID = model.id
    settings.autoTitle = false
    return settings
}

@MainActor func testEngine(_ transport: FakeTransport, _ settings: Settings = testSettings(), device: Device = Device()) throws -> Engine {
    let store = try Store(temporaryFolder())
    try store.save(settings)
    return try Engine(store: store, device: device, transport: transport)
}

@MainActor func finish(_ session: Session) async { await session.task?.value }

/// Lets a literal stand where only `.text` or `.data` is needed
func js(_ json: JSON) -> JSON { json }
