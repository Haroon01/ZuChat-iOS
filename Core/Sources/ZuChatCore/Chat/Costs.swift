import Foundation

/// What OpenRouter asks for a token, in US dollars
public struct Price: Codable, Sendable, Hashable {
    public var input: Double
    public var output: Double
    public var cached: Double

    init?(_ json: JSON) {
        // -1 marks models that pass requests on at changing prices
        guard let input = json["prompt"].double, let output = json["completion"].double, input >= 0, output >= 0 else { return nil }
        self.input = input
        self.output = output
        cached = json["input_cache_read"].double ?? input
    }
}

/// In US dollars
public struct Cost: Sendable, Hashable {
    /// nil when only the total is known
    public var input: Double?
    public var output: Double?
    public var total: Double
    /// Reported by the provider, not worked out from today's prices
    public var isExact: Bool

    public init?(_ usage: Usage, price: Price?) {
        var parts: (Double, Double)?
        if let price {
            let cached = min(usage.cached, usage.prompt)
            parts = (Double(usage.prompt - cached) * price.input + Double(cached) * price.cached, Double(usage.completion) * price.output)
        }
        if let total = usage.cost {
            self.total = total
            isExact = true
            // The listed prices only say how the real amount is divided
            if let (input, output) = parts, input + output > 0 {
                self.input = total * input / (input + output)
                self.output = total * output / (input + output)
            }
        } else if let (input, output) = parts {
            (self.input, self.output, total, isExact) = (input, output, input + output, false)
        } else { return nil }
    }
}

/// The public price list of OpenRouter. Reading it is free, needs no key and is done once a day.
struct PriceList: Codable, Sendable {
    var prices: [String: Price] = [:]
    var date = Date.distantPast

    static let url = "https://openrouter.ai/api/v1/models"

    init(prices: [String: Price] = [:], date: Date = .distantPast) {
        self.prices = prices
        self.date = date
    }

    init(json: JSON) {
        date = .now
        for model in json["data"].array ?? [] {
            if let slug = model["id"].string, let price = Price(model["pricing"]) { prices[slug] = price }
        }
    }

    /// `model:nitro` and the like cost the same as the model unless they are in the list themselves
    subscript(slug: String) -> Price? { prices[slug] ?? prices[String(slug.prefix { $0 != ":" })] }
}

extension Engine {
    /// nil when neither the provider nor the price list tells
    public func cost(of message: Message) -> Cost? {
        guard message.role == .assistant, let usage = message.usage else { return nil }
        let provider = message.modelID.flatMap(settings.model).flatMap(settings.provider)
        let slug = message.modelSlug ?? message.modelID.flatMap(settings.model)?.slug ?? ""
        return Cost(usage, price: provider == nil || provider?.host == "openrouter.ai" ? priceList[slug] : nil)
    }

    /// Every version of every reply was paid for
    public func cost(of chat: Chat) -> Cost? {
        let all = chat.nodes.flatMap(\.messages).compactMap(cost)
        guard !all.isEmpty else { return nil }
        var usage = Usage()
        usage.cost = all.reduce(0) { $0 + $1.total }
        var sum = Cost(usage, price: nil)
        sum?.isExact = all.allSatisfy(\.isExact)
        return sum
    }
}

extension Chat {
    /// How much of the context the next request fills: what the last reply reported, and a guess for the text since then
    public func estimatedContext(draft: String = "") -> Int {
        var known = 0, letters = draft.utf8.count
        for message in messages.reversed() {
            if message.role == .assistant, let tokens = message.contextTokens {
                known = tokens
                break
            }
            for part in message.parts {
                if let text = part.text { letters += text.utf8.count } else if let reasoning = part.reasoning { letters += reasoning.text.utf8.count }
            }
            // Nothing before a summary is sent
            if message.isCheckpoint { break }
        }
        return known + letters / 4
    }
}
