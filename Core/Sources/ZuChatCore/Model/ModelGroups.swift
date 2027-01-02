import Foundation

/// Which models of a company come first, and where the others are: the rules of docs/model-grouping.md.
extension ModelFolder {
    public struct Group: Identifiable, Sendable {
        public enum Kind: String, Sendable, CaseIterable { case previous = "Previous Versions", media = "Image and Audio", other = "Other Models" }

        public let kind: Kind
        public let items: [Item]
        public var id: Kind { kind }
    }

    /// What a company's models are called, by OpenRouter's key, and whether a line that it has not renewed stays among the main ones.
    /// The only thing here that knows any names. Other companies have one plain list.
    private static let families: [String: (name: String, keepsOlder: Bool)] = [
        "anthropic": ("claude", true), "openai": ("gpt", false), "google": ("gemini", true), "deepseek": ("deepseek", false), "qwen": ("qwen", true), "mistralai": ("mistral", true),
        "x-ai": ("grok", true), "meta": ("muse", true), "meta-llama": ("muse", true), "moonshotai": ("kimi", false), "z-ai": ("glm", false), "minimax": ("minimax", true),
    ]
    /// With fewer models a company has one plain list
    private static let few = 6

    /// Whether it has to be looked for in a group
    public func isFolded(_ model: Model) -> Bool { groups.contains { $0.items.contains { $0.model.slug == model.slug } } }

    static func grouped(_ items: [Item], of key: String) -> (main: [Item], groups: [Group]) {
        guard let family = families[key], items.count >= few else { return (items, []) }
        // A variant goes where its model goes, so only one of them is looked at
        var order: [String] = [], variants: [String: [(item: Item, traits: Traits)]] = [:]
        for item in items {
            let traits = Traits(item.model, family: family.name)
            if variants[traits.model] == nil { order.append(traits.model) }
            variants[traits.model, default: []].append((item, traits))
        }
        let sets = order.map { model in
            let all = variants[model]!, first = all.firstIndex { !$0.traits.isVariant } ?? 0
            return Set(traits: all[first].traits, item: all[first].item, others: all.enumerated().filter { $0.offset != first }.map(\.element.item))
        }

        let numbered = sets.filter { $0.traits.version != nil && !$0.traits.hasLetter }.compactMap(\.traits.version).max() ?? 0
        var newest: [String: Set] = [:]
        for set in sets {
            // 4o and 5V are beside the numbers, and given up once there is a higher one
            guard let version = set.traits.version, !(set.traits.hasLetter && version < numbered) else { continue }
            if let other = newest[set.traits.line], (other.traits.version ?? 0, other.item.model.created) >= (version, set.item.model.created) { continue }
            newest[set.traits.line] = set
        }
        let generation = newest.values.compactMap(\.traits.version).max()?.rounded(.down) ?? 0
        let main = newest.values.filter { family.keepsOlder || ($0.traits.version ?? 0) >= generation }, open = Swift.Set(main.map(\.item.id))
        guard !open.isEmpty else { return (items, []) }

        // The names do not tell which model is the largest, but the price does, more or less
        let sorted = sets.enumerated().filter { open.contains($0.element.item.id) }.sorted { a, b in
            let (first, second) = (a.element.item.model.price?.message ?? -1, b.element.item.model.price?.message ?? -1)
            return first == second ? a.offset < b.offset : first > second
        }.flatMap { [$0.element.item] + $0.element.others }
        let shown = Swift.Set(sorted.map(\.id)), kinds = Dictionary(sets.flatMap { set in ([set.item] + set.others).map { ($0.id, set.traits.kind) } }) { first, _ in first }
        let groups = Group.Kind.allCases.map { kind in Group(kind: kind, items: items.filter { !shown.contains($0.id) && kinds[$0.id] == kind }) }
        return (sorted, groups.filter { !$0.items.isEmpty })
    }

    /// A model with its variants
    private struct Set { let traits: Traits, item: Item, others: [Item] }

    /// What a name says
    private struct Traits {
        /// Without one it cannot be compared with others, and belongs to the group
        private(set) var version: Double?
        /// Where it goes unless it is a main model
        private(set) var kind = Group.Kind.previous
        /// "flash lite", "sol pro", or nothing at all
        private(set) var line = ""
        /// 4o and 5V
        private(set) var hasLetter = false
        /// The same model on other terms: "free", "TEE", "Custom Tools"
        private(set) var isVariant = false
        /// The same for a model and its variants
        let model: String

        init(_ model: Model, family: String) {
            var words = model.parts?.words ?? [], left: [String] = []
            while let place = words.indices.first(where: { Self.isVariant(words, $0) > 0 }) {
                words.removeSubrange(place..<place + Self.isVariant(words, place))
                isVariant = true
            }
            let texts = words.map { $0.text.lowercased() }
            self.model = texts.isEmpty ? model.slug : texts.joined(separator: " ")
            if model.makesMedia { kind = .media } else if texts.first != family || words.contains(where: \.isSize) || texts.contains("latest") || texts.contains("decision") { kind = .other }
            guard kind == .previous else { return }
            for (word, text) in zip(words, texts).dropFirst() {
                if word.isVersion, version == nil {
                    let digits = text.drop { !$0.isNumber }.prefix { $0.isNumber || $0 == "." }
                    // 4.20 is less than 4.7, as at xAI
                    version = Double(digits)
                    hasLetter = text.last?.isLetter == true
                    if hasLetter { left.append(String(text.suffix(1))) }
                } else if !word.isDate, !["preview", "exp", "experimental"].contains(text) { left.append(text) }
            }
            line = left.joined(separator: " ")
            if version == nil { kind = .other }
        }

        /// How many words of it stand there
        private static func isVariant(_ words: [ModelName.Word], _ place: Int) -> Int {
            switch words[place].text.lowercased() {
            case "free", "tee": 1
            case "custom": place + 1 < words.count && words[place + 1].text.lowercased() == "tools" ? 2 : 0
            default: 0
            }
        }
    }
}
