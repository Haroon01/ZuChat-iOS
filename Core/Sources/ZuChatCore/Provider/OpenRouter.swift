import Foundation
import Observation

/// The one service that ZuChat talks to
public enum OpenRouter {
    public static let api = "https://openrouter.ai/api/v1"
    public static let keysPage = "https://openrouter.ai/settings/keys"
    public static let creditsPage = "https://openrouter.ai/settings/credits"
    /// Under which the Android app knows it
    static let id: ID = "d5734028-d39b-4d41-9841-fd648d65440e"

    /// Finds the key and the saved models of OpenRouter in a list of providers. A key counts only if it was used for openrouter.ai:
    /// one of another service must never be sent there.
    static func account(among providers: [JSON]) -> JSON {
        let mine = providers.filter { provider in
            guard let address = provider["baseUrl"].string?.nonBlank else { return provider["id"].string == id }
            return URL(string: address.trimmed)?.host()?.lowercased() == "openrouter.ai"
        }
        let withKey = mine.filter { $0["apiKey"].string?.isBlank == false }
        var account = withKey.first { $0["enabled"].bool != false } ?? withKey.first ?? mine.first ?? [:]
        var known = Set<ID>()
        let models = ([account] + mine).flatMap { $0["models"].array ?? [] }.filter { $0["id"].string.map { known.insert($0).inserted } == true }
        for (key, value) in ["id": .string(id), "type": "openai", "name": "OpenRouter", "baseUrl": .string(api), "enabled": true, "models": .array(models)] as [String: JSON] {
            account.set(key, value)
        }
        return account
    }
}

/// What OpenRouter tells about the key. Asking is free.
extension Client {
    /// Throws when the key is not accepted. An own limit of the key that is used up counts as well.
    public func checkKey() async throws {
        var request = HTTPRequest(OpenRouter.api + "/key", headers: headers())
        request.timeout = 20
        let key = try await transport.json(request)["data"]
        if let left = key["limit_remaining"].double, left <= 0 { throw APIError("The limit of this key is used up") }
    }

    /// What is left to spend, in US dollars
    public func balance() async throws -> Double {
        var request = HTTPRequest(OpenRouter.api + "/credits", headers: headers())
        request.timeout = 20
        let json = try await transport.json(request)["data"]
        guard let bought = json["total_credits"].double, let used = json["total_usage"].double else { throw APIError("OpenRouter did not tell the balance") }
        return bought - used
    }
}

/// Which models no company can run at the moment. Asking needs no key and is free; an answer counts for five minutes.
@MainActor @Observable public final class Uptime {
    /// Found offline when they were last asked for
    private var offline: Set<String> = []
    @ObservationIgnored private var asked: [String: Date] = [:]
    @ObservationIgnored private var running: [String: Task<Bool, Never>] = [:]
    @ObservationIgnored private var waiting: [String] = []
    @ObservationIgnored private let transport: any Transport

    private static let keeps = 300.0
    private static let atOnce = 4

    init(_ transport: any Transport) { self.transport = transport }

    /// For lists. Ask with `appeared` first.
    public func isOffline(_ model: Model) -> Bool { offline.contains(model.slug) }

    /// Found offline within the last five minutes
    public func wasOffline(_ model: Model) -> Bool { isOffline(model) && isFresh(model.slug) }

    private func isFresh(_ slug: String) -> Bool { asked[slug].map { -$0.timeIntervalSinceNow < Self.keeps } ?? false }

    /// A row of a list came on screen
    public func appeared(_ model: Model) {
        guard !isFresh(model.slug), running[model.slug] == nil, !waiting.contains(model.slug) else { return }
        waiting.append(model.slug)
        next()
    }

    /// Rows that were only passed are not asked for
    public func disappeared(_ model: Model) { waiting.removeAll { $0 == model.slug } }

    private func next() {
        while running.count < Self.atOnce, !waiting.isEmpty { _ = start(waiting.removeFirst()) }
    }

    /// Asks now, whatever is known
    public func ask(_ model: Model) async -> Bool { await (running[model.slug] ?? start(model.slug)).value }

    private func start(_ slug: String) -> Task<Bool, Never> {
        let task = Task {
            var request = HTTPRequest("\(OpenRouter.api)/models/\(slug)/endpoints")
            request.timeout = 10
            // Without an answer a model counts as usable
            let json = try? await transport.json(request)
            let isOffline = json.map(Self.saysOffline) ?? false
            if json != nil { asked[slug] = .now }
            if isOffline { offline.insert(slug) } else if offline.contains(slug) { offline.remove(slug) }
            running[slug] = nil
            next()
            return isOffline
        }
        running[slug] = task
        return task
    }

    /// Only when every company that runs it was up for 0% of the last minutes. `status` says something else and must not be used, and names that
    /// lead to other models have no companies of their own.
    nonisolated static func saysOffline(_ json: JSON) -> Bool {
        let companies = json["data"]["endpoints"].array ?? []
        return !companies.isEmpty && companies.allSatisfy { ($0["uptime_last_5m"].double ?? $0["uptime_last_30m"].double) == 0 }
    }
}
