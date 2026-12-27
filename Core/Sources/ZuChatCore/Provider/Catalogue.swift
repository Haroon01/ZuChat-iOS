import Foundation

/// Lists of models, their abilities, and balances
extension Client {
    public func models() async throws -> [Model] {
        if provider.kind == .google { return try await googleModels() }
        let json = try await transport.json(HTTPRequest(provider.baseURL + "/models", headers: headers()))
        return (json["data"].array ?? []).compactMap { item in
            guard let slug = item["id"].string else { return nil }
            var model = Model(slug: slug, name: item["display_name"].string ?? (isOpenRouter ? item["name"].string : nil))
            // OpenRouter describes its models itself, which is newer than any built-in list
            if isOpenRouter, item["architecture"].object != nil {
                func modalities(_ key: String) -> [Modality] {
                    let names = (item["architecture"][key].array ?? []).compactMap(\.string)
                    return names.contains("image") ? [.text, .image] : [.text]
                }
                model.input = modalities("input_modalities")
                model.output = modalities("output_modalities")
                let supported = (item["supported_parameters"].array ?? []).compactMap(\.string)
                model.abilities = (supported.contains("tools") ? [.tool] : []) + (supported.contains("reasoning") ? [.reasoning] : [])
                if let context = item["context_length"].int { model.contextLength = context }
            } else {
                model = ModelCatalogue.shared.describe(model)
            }
            return model
        }
    }

    private var isOpenRouter: Bool { provider.host == "openrouter.ai" }

    public enum Check: Sendable, CaseIterable { case whole, streaming, tool }

    /// Sends one short message to check the key and model
    public func test(_ model: Model, _ check: Check = .whole) async throws -> String {
        guard check == .tool else {
            return try await reply(to: [.user("Say hello in one short sentence.")], Parameters(model: model, streams: check == .streaming)).text
        }
        var model = model
        if !model.can(.tool) { model.abilities.append(.tool) }
        let tool = Tool(name: "get_weather", description: "Get the weather of a city", schema: .input(["city": .field("string", "Name of the city")], required: ["city"])) { _ in [] }
        let reply = try await reply(to: [.user("What is the weather in London? Use the get_weather tool.")], Parameters(model: model, tools: [tool]))
        guard let call = reply.tools.first else { return "Tool not called, response: \(reply.text)" }
        return "Called: \(call.name)  Args: \(call.input)"
    }

    /// The balance, or nil when no query is set up
    public func balance() async throws -> String? {
        let query = provider.quota
        guard query.enabled else { return nil }
        let key = key
        func fill(_ text: String) -> String {
            text.replacingOccurrences(of: "{{baseUrl}}", with: provider.baseURL)
                .replacingOccurrences(of: "{{apiKey}}", with: key)
        }
        var headers: [String: String] = [:]
        for header in query.headers ?? defaultQuotaHeaders where !header.name.isBlank {
            headers[header.name.trimmed] = fill(header.value)
        }
        var request = HTTPRequest(fill(query.url.trimmed), headers: headers)
        if query.method == "POST" {
            request.method = "POST"
            request.body = (try? JSON(parsing: fill(query.body))) ?? [:]
        }
        let value = try ResultExpression.evaluate(query.resultPath, on: await transport.json(request))
        return Double(value).map { String(format: "%.2f", $0) } ?? value
    }

    private var defaultQuotaHeaders: [Header] {
        switch provider.kind {
        case .claude: [Header("x-api-key", "{{apiKey}}")]
        case .google: [Header("x-goog-api-key", "{{apiKey}}")]
        default: [Header("Authorization", "Bearer {{apiKey}}")]
        }
    }
}

/// Small sums over a JSON reply, such as `data.total_credits - data.total_usage` or `list[0].total`
public enum ResultExpression {
    public static func evaluate(_ expression: String, on json: JSON) throws -> String {
        var tokens = expression.matches(of: /[+\-*\/()]|"[^"]*"|[^\s+\-*\/()"]+/).map { String($0.output) }[...]
        let value = try sum(&tokens, json)
        guard tokens.isEmpty else { throw APIError("Cannot read \(expression)") }
        if let number = value.double, case .double = value { return number == number.rounded() ? String(Int(number)) : String(number) }
        return value.content ?? value.text
    }

    private static func sum(_ tokens: inout ArraySlice<String>, _ json: JSON) throws -> JSON {
        var left = try product(&tokens, json)
        while let op = tokens.first, op == "+" || op == "-" {
            tokens.removeFirst()
            let right = try product(&tokens, json)
            if op == "+", left.double == nil || right.double == nil {
                left = .string((left.content ?? "") + (right.content ?? ""))
            } else {
                left = .double(try number(left) + (op == "+" ? 1 : -1) * number(right))
            }
        }
        return left
    }

    private static func product(_ tokens: inout ArraySlice<String>, _ json: JSON) throws -> JSON {
        var left = try value(&tokens, json)
        while let op = tokens.first, op == "*" || op == "/" {
            tokens.removeFirst()
            let right = try number(value(&tokens, json))
            left = .double(op == "*" ? try number(left) * right : try number(left) / right)
        }
        return left
    }

    private static func number(_ json: JSON) throws -> Double {
        guard let value = json.double else { throw APIError("Not a number: \(json.text)") }
        return value
    }

    private static func value(_ tokens: inout ArraySlice<String>, _ json: JSON) throws -> JSON {
        guard let token = tokens.popFirst() else { throw APIError("The result expression is incomplete") }
        if token == "(" {
            let value = try sum(&tokens, json)
            guard tokens.popFirst() == ")" else { throw APIError("Missing )") }
            return value
        }
        if token == "-" { return .double(-(try number(value(&tokens, json)))) }
        if token.hasPrefix("\"") { return .string(String(token.dropFirst().dropLast())) }
        if let number = Double(token) { return .double(number) }
        var result = json
        for step in token.matches(of: /[^.\[\]]+/) {
            let key = String(step.output)
            result = result.array != nil ? result[Int(key) ?? -1] : result[key]
        }
        guard !result.isNull else { throw APIError("\(token) is not in the reply") }
        return result
    }
}
