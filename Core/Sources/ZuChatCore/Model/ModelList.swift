import Foundation

/// The models of OpenRouter, from its public list. Never changed: a newer list takes its place.
public final class ModelList: Sendable {
    public static let empty = ModelList([], checked: .distantPast)

    /// Those that can be chosen, in OpenRouter's order
    public let models: [Model]
    /// The same by company
    public let folders: [ModelFolder]
    /// Those whose names say no company
    public let others: [ModelFolder.Item]
    /// The folders, and one more for the others
    public let companies: [ModelFolder]
    public let checked: Date
    /// All of them, also what is not shown
    private let all: [String: Model]
    /// In `companies`, by slug: which folder, and where in it
    private let places: [String: (Int, Int)]

    public init(_ models: [Model], checked: Date) {
        all = Dictionary(models.map { ($0.slug, $0) }) { first, _ in first }
        self.models = models.filter(\.isShown)
        (folders, others) = ModelFolder.sort(self.models)
        companies = folders + [ModelFolder.others(others)].compactMap(\.self)
        places = Dictionary(companies.enumerated().flatMap { place, folder in folder.items.enumerated().map { ($1.model.slug, (place, $0)) } }) { first, _ in first }
        self.checked = checked
    }

    /// Reads the list as OpenRouter sends it. An entry that makes no sense is left out.
    public convenience init(_ data: Data, checked: Date) throws {
        self.init(try JSONDecoder().decode(Answer.self, from: data).data.compactMap { $0.entry.map { Model($0) } }, checked: checked)
    }

    public var isEmpty: Bool { models.isEmpty }

    /// Endings that only choose between the servers of a model. They are not in the list.
    private static let routes: Set = ["nitro", "floor", "online", "exacto"]

    private static func base(_ slug: String) -> String? {
        let parts = slug.split(separator: ":")
        return parts.count == 2 && routes.contains(String(parts[1])) ? String(parts[0]) : nil
    }

    public func model(_ slug: String) -> Model? {
        if let model = all[slug] { return model.isShown ? model : nil }
        guard let base = Self.base(slug), let model = all[base], model.isShown, let ending = slug.split(separator: ":").last else { return nil }
        var new = Model(slug: slug, name: "\(model.name) (\(ending))")
        new.input = model.input
        new.output = model.output
        new.makesMedia = model.makesMedia
        new.abilities = model.abilities
        new.contextLength = model.contextLength
        new.price = model.price
        return new
    }

    /// The company of a model, also with an ending that is not in the list
    public func folder(of model: Model) -> ModelFolder? { (places[model.slug] ?? Self.base(model.slug).flatMap { places[$0] }).map { companies[$0.0] } }

    /// With the names it has in the list
    public func item(_ model: Model) -> ModelFolder.Item {
        if let (folder, item) = places[model.slug] { return companies[folder].items[item] }
        return ModelFolder.Item(model, of: folder(of: model).flatMap { $0.isOther ? nil : $0 })
    }

    /// In the order of the companies
    public func matching(_ query: String) -> [ModelFolder.Item] { companies.flatMap { $0.matching(query) } }

    func price(of slug: String) -> Price? { all[slug]?.price ?? Self.base(slug).flatMap { all[$0]?.price } }
}

private struct Answer: Decodable {
    /// One bad entry must not cost the others
    struct Item: Decodable {
        var entry: Entry?
        init(from decoder: any Decoder) throws { entry = try? Entry(from: decoder) }
    }

    struct Entry: Decodable {
        struct Architecture: Decodable { var input_modalities: [String]?; var output_modalities: [String]? }
        var id: String
        var name: String?
        var architecture: Architecture?
        var supported_parameters: [String]?
        var context_length: Int?
        var created: Double?
        var pricing: JSON?
        var endpoints: [String]?
    }

    var data: [Item]
}

extension Model {
    fileprivate init(_ entry: Answer.Entry) {
        self.init(slug: entry.id, name: entry.name)
        func kinds(_ names: [String]?) -> [Modality] {
            guard let names else { return [.text] }
            return (names.contains("text") ? [.text] : []) + (names.contains("image") ? [.image] : [])
        }
        input = kinds(entry.architecture?.input_modalities)
        output = kinds(entry.architecture?.output_modalities)
        makesMedia = entry.architecture?.output_modalities?.contains { ["image", "audio", "video"].contains($0) } ?? false
        created = entry.created.flatMap { Int(exactly: $0.rounded()) } ?? 0
        let supported = entry.supported_parameters ?? []
        abilities = (supported.contains("tools") ? [.tool] : []) + (supported.contains("reasoning") ? [.reasoning] : [])
        contextLength = entry.context_length ?? 0
        price = entry.pricing.flatMap { Price($0) }
        if let endpoints = entry.endpoints {
            canChat = endpoints.contains("/api/v1/chat/completions")
            isBatch = endpoints.contains("/api/v1/batches")
        }
    }
}

extension Settings {
    /// Finds a model by its id. One that OpenRouter took away keeps its name and is marked as gone.
    public func model(_ id: ID?, in list: ModelList) -> Model? {
        guard let id = id?.nonBlank else { return nil }
        let saved = savedModel(id)
        let slug = saved?["modelId"].string?.nonBlank ?? id
        if let model = list.model(slug) { return model.id == id ? model : Model(model, id: id) }
        // Ids of models that were never saved here and are not OpenRouter's lead nowhere
        guard var model = saved.flatMap(Model.init(saved:)) ?? (id.contains("/") ? Model(slug: id) : nil) else { return nil }
        // Before there is a list, nearly every model can do both
        if saved == nil { model.abilities = [.tool, .reasoning] }
        model.isGone = !list.isEmpty
        return model
    }

    /// The model of the chat, of its assistant or the default, whichever is there first
    public func model(of chat: Chat, in list: ModelList) -> Model? {
        for id in [chat.config?.modelID, assistant(chat.assistantID).modelID, chatModelID] {
            if let model = model(id, in: list) { return model }
        }
        return nil
    }

    /// Fixes the current choices on a chat when it starts, so later changes to the assistant leave it alone
    func bind(_ chat: inout Chat, in list: ModelList) {
        let model = model(of: chat, in: list)
        if chat.config == nil {
            chat.config = ChatConfig()
            chat.config?.reasoning = assistant(chat.assistantID).reasoning
        } else if model == nil { return }
        if chat.config?.modelID != model?.id { chat.config?.modelID = model?.id }
    }
}
