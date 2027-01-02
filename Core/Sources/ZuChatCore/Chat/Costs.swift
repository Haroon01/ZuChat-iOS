import Foundation

/// What OpenRouter asks for a token, in US dollars
public struct Price: Sendable, Hashable {
    public var input: Double
    public var output: Double
    public var cached: Double
    /// The provider asks for keeping a prompt, which some only do when it is marked
    var writesCache = false

    init?(_ json: JSON) {
        // -1 marks models that pass requests on at changing prices
        guard let input = json["prompt"].double, let output = json["completion"].double, input >= 0, output >= 0 else { return nil }
        self.input = input
        self.output = output
        cached = json["input_cache_read"].double ?? input
        writesCache = json["input_cache_write"].double ?? 0 > 0
    }

    /// What a message costs in cents. It is taken as 10,000 tokens in and 1,000 out, without the cache.
    var message: Double { ((input * 10_000 + output * 1_000) * 100 * 1e6).rounded() / 1e6 }  // Rounded, as 0.5 would otherwise come out as a little less

    /// How much a message costs, from 1 to 5, or 0 when it is free
    public var step: Int {
        guard input > 0 || output > 0 else { return 0 }
        let cents = message
        return 1 + [0.5, 2, 5, 12].count { cents >= $0 }
    }
}

/// In US dollars
public struct Cost: Sendable, Hashable {
    /// nil when only the total is known
    public var input: Double?
    public var output: Double?
    public var total: Double
    /// Reported by OpenRouter, not worked out from today's prices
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

extension Engine {
    /// nil when neither the reply nor the list of models tells
    public func cost(of message: Message) -> Cost? {
        guard message.role == .assistant, let usage = message.usage else { return nil }
        return Cost(usage, price: (message.modelSlug ?? model(message.modelID)?.slug).flatMap(models.price))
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
