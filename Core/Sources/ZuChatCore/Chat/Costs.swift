import Foundation

/// What OpenRouter asks for a token, in US dollars
public struct Price: Sendable, Hashable {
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
