import Foundation

public enum ReasoningLevel: String, Sendable, CaseIterable, JSONField {
    case off, auto, low, medium, high, xhigh, max

    public var budget: Int {
        switch self {
        case .off: 0
        case .auto: -1
        case .low: 1000
        case .medium: 2000
        case .high: 8000
        case .xhigh: 16000
        case .max: 32000
        }
    }
    public var effort: String { self == .off ? "none" : rawValue }
}

public enum Modality: String, Sendable, JSONField, CaseIterable { case text = "TEXT", image = "IMAGE" }
public enum Ability: String, Sendable, JSONField, CaseIterable { case tool = "TOOL", reasoning = "REASONING" }
public enum ModelType: String, Sendable, JSONField, CaseIterable { case chat = "CHAT", embedding = "EMBEDDING" }

/// Tools the provider runs itself
public enum BuiltInTool: String, Sendable, CaseIterable, JSONField {
    case search, urlContext = "url_context", imageGeneration = "image_generation"
    public init?(field: JSON) { self.init(rawValue: field["type"].string ?? "") }
    public var field: JSON { ["type": .string(rawValue)] }
}

public struct Model: JSONBacked, Identifiable {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }

    public init(slug: String, name: String? = nil, id: ID = newID()) {
        raw = ["id": .string(id), "modelId": .string(slug), "displayName": .string(name ?? slug)]
    }

    public var id: ID { get { raw["id", default: ""] } set { raw["id", default: ""] = newValue } }
    /// The provider's name for the model, such as "openai/gpt-5"
    public var slug: String { get { raw["modelId", default: ""] } set { raw["modelId", default: ""] = newValue } }
    public var name: String { get { raw["displayName", default: ""] } set { raw["displayName", default: ""] = newValue } }
    public var type: ModelType { get { raw["type", default: .chat] } set { raw["type", default: .chat] = newValue } }
    public var input: [Modality] {
        get { raw["inputModalities", default: [.text]] } set { raw["inputModalities", default: []] = newValue }
    }
    public var output: [Modality] {
        get { raw["outputModalities", default: [.text]] } set { raw["outputModalities", default: []] = newValue }
    }
    public var abilities: [Ability] {
        get { raw["abilities", default: []] } set { raw["abilities", default: []] = newValue }
    }
    public var tools: [BuiltInTool] { get { raw["tools", default: []] } set { raw["tools", default: []] = newValue } }
    public var contextLength: Int {
        get { raw["contextLength", default: 1_000_000] } set { raw["contextLength", default: 0] = newValue }
    }
    public var title: String { name.nonBlank ?? slug }
    public func can(_ ability: Ability) -> Bool { abilities.contains(ability) }
}

extension Array where Element == Model {
    /// Every space-separated keyword must be in the name or slug
    public func matching(_ query: String) -> [Model] {
        let words = query.split(separator: " ")
        return filter { m in
            words.allSatisfy { m.slug.range(of: $0, options: .caseInsensitive) != nil
                || m.name.range(of: $0, options: .caseInsensitive) != nil }
        }
    }
}

public struct Header: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init(_ name: String, _ value: String) { raw = ["name": .string(name), "value": .string(value)] }
    public var name: String { get { raw["name", default: ""] } set { raw["name", default: ""] = newValue } }
    public var value: String { get { raw["value", default: ""] } set { raw["value", default: ""] = newValue } }
}

/// How to ask a provider for the balance; `{{baseUrl}}` and `{{apiKey}}` are filled in
public struct QuotaQuery: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init(url: String, path: String) {
        raw = ["enabled": true, "url": .string(url), "resultPath": .string(path)]
    }
    public var enabled: Bool { get { raw["enabled", default: false] } set { raw["enabled", default: false] = newValue } }
    public var method: String { get { raw["method", default: "GET"] } set { raw["method", default: ""] = newValue } }
    public var url: String { get { raw["url", default: "{{baseUrl}}/credits"] } set { raw["url", default: ""] = newValue } }
    /// nil when the provider type's usual header applies
    public var headers: [Header]? {
        get { raw["headers", as: [Header].self] } set { raw["headers", as: [Header].self] = newValue }
    }
    public var body: String { get { raw["body", default: ""] } set { raw["body", default: ""] = newValue } }
    public var resultPath: String {
        get { raw["resultPath", default: "data.total_usage"] } set { raw["resultPath", default: ""] = newValue }
    }
}

public struct Provider: JSONBacked, Identifiable {
    /// `account` covers sign-in providers from an Android backup, which this app keeps but cannot use
    public enum Kind: String, Sendable, CaseIterable { case openai, google, claude, account }

    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }

    public init(_ kind: Kind, name: String, id: ID = newID(), url: String? = nil, quota: QuotaQuery? = nil) {
        raw = JSON.fields([
            "type": .string(kind.rawValue), "id": .string(id), "name": .string(name),
            "baseUrl": .string(url ?? kind.defaultURL), "quotaQuery": quota?.raw, "enabled": true,
        ])
    }

    public var id: ID { get { raw["id", default: ""] } set { raw["id", default: ""] = newValue } }
    public var kind: Kind {
        get { Kind(rawValue: raw["type"].string ?? "") ?? .account }
        set { raw["type", default: ""] = newValue.rawValue }
    }
    public var enabled: Bool { get { raw["enabled", default: true] } set { raw["enabled", default: true] = newValue } }
    public var name: String { get { raw["name", default: ""] } set { raw["name", default: ""] = newValue } }
    public var models: [Model] { get { raw["models", default: []] } set { raw["models", default: []] = newValue } }
    public var apiKey: String { get { raw["apiKey", default: ""] } set { raw["apiKey", default: ""] = newValue } }
    public var baseURL: String {
        get { raw["baseUrl", default: kind.defaultURL] } set { raw["baseUrl", default: ""] = newValue }
    }
    public var quota: QuotaQuery {
        get { raw["quotaQuery", default: QuotaQuery(raw: [:])] }
        set { raw["quotaQuery", default: newValue] = newValue }
    }

    // OpenAI
    public var chatPath: String {
        get { raw["chatCompletionsPath", default: "/chat/completions"] }
        set { raw["chatCompletionsPath", default: ""] = newValue }
    }
    public var usesResponses: Bool {
        get { raw["useResponseApi", default: false] } set { raw["useResponseApi", default: false] = newValue }
    }
    public var responsesPath: String {
        get { raw["responsesPath", default: "/responses"] } set { raw["responsesPath", default: ""] = newValue }
    }
    public var sendsPastReasoning: Bool {
        get { raw["includeHistoryReasoning", default: true] }
        set { raw["includeHistoryReasoning", default: true] = newValue }
    }

    // Claude
    public var promptCaching: Bool {
        get { raw["promptCaching", default: false] } set { raw["promptCaching", default: false] = newValue }
    }
    public var cacheOneHour: Bool {
        get { raw["promptCacheTtl"].string == "1h" } set { raw.set("promptCacheTtl", newValue ? "1h" : "5m") }
    }

    // Google
    public var vertex: Bool {
        get { raw["vertexAI", default: false] } set { raw["vertexAI", default: false] = newValue }
    }

    public var host: String { URL(string: baseURL)?.host()?.lowercased() ?? "" }
    /// Chat Completions has no web search tool; the other protocols do
    public var supportsBuiltInSearch: Bool { kind == .openai ? usesResponses : kind != .account }
}

extension Provider.Kind {
    public var defaultURL: String {
        switch self {
        case .openai: "https://api.openai.com/v1"
        case .google: "https://generativelanguage.googleapis.com/v1beta"
        case .claude: "https://api.anthropic.com/v1"
        case .account: ""
        }
    }
    public var title: String {
        switch self {
        case .openai: "OpenAI"
        case .google: "Google"
        case .claude: "Claude"
        case .account: "Account"
        }
    }
}

extension Provider {
    /// Same ids as Android, so an imported provider replaces its built-in entry
    public static let builtIn: [Provider] = [
        Provider(.openai, name: "OpenRouter", id: "d5734028-d39b-4d41-9841-fd648d65440e",
                 url: "https://openrouter.ai/api/v1",
                 quota: QuotaQuery(url: "{{baseUrl}}/credits", path: "data.total_credits - data.total_usage")),
        Provider(.openai, name: "OpenAI", id: "1eeea727-9ee5-4cae-93e6-6fb01a4d051e"),
        Provider(.google, name: "Gemini", id: "6ab18148-c138-4394-a46f-1cd8c8ceaa6d"),
        Provider(.claude, name: "Claude", id: "5b0b4b0a-6f0c-4d6c-9c1e-2f7f1a6c3d10"),
        Provider(.openai, name: "DeepSeek", id: "f099ad5b-ef03-446d-8e78-7e36787f780b",
                 url: "https://api.deepseek.com/v1",
                 quota: QuotaQuery(url: "{{baseUrl}}/user/balance", path: "balance_infos[0].total_balance")),
        {
            var xai = Provider(.openai, name: "xAI", id: "ff3cde7e-0f65-43d7-8fb2-6475c99f5990",
                               url: "https://api.x.ai/v1")
            xai.usesResponses = true
            return xai
        }(),
        Provider(.openai, name: "Moonshot AI", id: "d6c4d8c6-3f62-4ca9-a6f3-7ade6b15ecc3",
                 url: "https://api.moonshot.cn/v1",
                 quota: QuotaQuery(url: "{{baseUrl}}/users/me/balance", path: "data.available_balance")),
        Provider(.openai, name: "Vercel AI Gateway", id: "386e0f29-8228-4512-affe-8fd8add82d88",
                 url: "https://ai-gateway.vercel.sh/v1",
                 quota: QuotaQuery(url: "{{baseUrl}}/credits", path: "balance")),
        Provider(.openai, name: "SiliconFlow", id: "56a94d29-c88b-41c5-8e09-38a7612d6cf8",
                 url: "https://api.siliconflow.cn/v1"),
        Provider(.openai, name: "Alibaba Cloud Model Studio", id: "f76cae46-069a-4334-ab8e-224e4979e58c",
                 url: "https://dashscope.aliyuncs.com/compatible-mode/v1"),
        Provider(.openai, name: "Zhipu AI", id: "3bc40dc1-b11a-46fa-863b-6306971223be",
                 url: "https://open.bigmodel.cn/api/paas/v4"),
        Provider(.claude, name: "MiniMax", id: "b4deabea-20fb-4101-a74c-65679c7e4754",
                 url: "https://api.minimaxi.com/anthropic/v1"),
    ]
}
