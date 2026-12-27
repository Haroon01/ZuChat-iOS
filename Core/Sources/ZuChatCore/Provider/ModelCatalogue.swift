import Foundation

/// What models can do, from models.dev. Providers name the same model differently, so entries are found by full id,
/// by name without the maker, and by canonical id; where they disagree the majority wins.
public final class ModelCatalogue: Sendable {
    public static let shared = ModelCatalogue()

    struct Entry { var votes = 0, imageIn = 0, imageOut = 0, tool = 0, reasoning = 0, contexts: [Int: Int] = [:] }

    private struct Provider: Decodable { var models: [String: Details]? }
    private struct Details: Decodable {
        struct Modalities: Decodable { var input: [String]?; var output: [String]? }
        struct Limit: Decodable { var context: Int? }
        var modalities: Modalities?
        var tool_call: Bool?
        var reasoning: Bool?
        var limit: Limit?
        var canonical_model_id: String?
    }

    private let index: [String: Entry]

    init(data: Data? = Bundle.module.url(forResource: "models_dev", withExtension: "json").flatMap { try? Data(contentsOf: $0) }) {
        var index: [String: Entry] = [:]
        let providers = data.flatMap { try? JSONDecoder().decode([String: Provider].self, from: $0) } ?? [:]
        for (id, details) in providers.values.lazy.flatMap({ $0.models ?? [:] }) {
            var keys: Set<String> = []
            for name in [id, details.canonical_model_id].compactMap({ $0?.lowercased() }) {
                keys.insert(name)
                keys.insert(Self.short(name))
            }
            for key in keys where !key.isEmpty {
                index[key, default: Entry()].votes += 1
                if details.modalities?.input?.contains("image") == true { index[key]?.imageIn += 1 }
                if details.modalities?.output?.contains("image") == true { index[key]?.imageOut += 1 }
                if details.tool_call == true { index[key]?.tool += 1 }
                if details.reasoning == true { index[key]?.reasoning += 1 }
                if let context = details.limit?.context, context > 0 { index[key]?.contexts[context, default: 0] += 1 }
            }
        }
        self.index = index
    }

    private static func short(_ name: String) -> String { name.split(separator: "/").last.map(String.init) ?? name }

    /// Fills in the abilities of a newly added model
    public func describe(_ model: Model) -> Model {
        var model = model
        let slug = model.slug.trimmed.lowercased()
        let names = [slug, Self.short(slug)].flatMap { [$0, String($0.prefix { $0 != ":" })] }
        guard let entry = names.lazy.compactMap({ self.index[$0] }).first else {
            // Unknown: nearly every chat model released in the last years can call tools
            model.abilities = [.tool]
            return model
        }
        func most(_ count: Int) -> Bool { count * 2 >= entry.votes }
        model.input = most(entry.imageIn) ? [.text, .image] : [.text]
        model.output = most(entry.imageOut) ? [.text, .image] : [.text]
        model.abilities = (most(entry.tool) ? [.tool] : []) + (most(entry.reasoning) ? [.reasoning] : [])
        if let context = entry.contexts.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key {
            model.contextLength = context
        }
        return model
    }
}
