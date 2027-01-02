import Foundation

public enum ReasoningLevel: String, Sendable, CaseIterable, JSONField {
    case off, auto, low, medium, high, xhigh, max

    public var effort: String { self == .off ? "none" : rawValue }
}

public enum Modality: String, Sendable, JSONField, CaseIterable { case text = "TEXT", image = "IMAGE" }
public enum Ability: String, Sendable, JSONField, CaseIterable { case tool = "TOOL", reasoning = "REASONING" }

/// A model of OpenRouter
public struct Model: Sendable, Hashable, Identifiable {
    /// The same as `slug`, but for models that were saved with an id of their own by older versions or on Android
    public let id: ID
    /// OpenRouter's id, such as "openai/gpt-5"
    public let slug: String
    /// OpenRouter's name, such as "OpenAI: GPT-5". The interface shows `title`.
    public let name: String
    /// Worked out once, as long lists ask for it while scrolling
    let parts: ModelName?
    public var input: [Modality] = [.text]
    public var output: [Modality] = [.text]
    /// Pictures, sound or video as well as text
    public var makesMedia = false
    public var abilities: [Ability] = []
    /// 0 when it is not known
    public var contextLength = 0
    public var price: Price?
    /// Answers at once, as a chat needs it
    public var canChat = true
    /// When OpenRouter added it, in seconds since 1970
    var created = 0
    /// For jobs that are answered later, at about half the price
    public var isBatch = false
    /// Not in the list of OpenRouter any more
    public var isGone = false

    public init(slug: String, name: String? = nil, id: ID? = nil) {
        self.id = id ?? slug
        self.slug = slug
        self.name = name?.nonBlank ?? slug
        parts = ModelName(slug: slug, name: self.name)
    }

    /// The same model under another id
    init(_ model: Model, id: ID) {
        self.id = id
        slug = model.slug
        name = model.name
        parts = model.parts
        input = model.input
        output = model.output
        makesMedia = model.makesMedia
        abilities = model.abilities
        contextLength = model.contextLength
        price = model.price
        canChat = model.canChat
        created = model.created
        isBatch = model.isBatch
        isGone = model.isGone
    }

    /// What the interface calls it, everywhere: "GPT 5.2 (Pro)"
    public var title: String { parts?.title ?? name }
    public func can(_ ability: Ability) -> Bool { abilities.contains(ability) }

    /// The one place that decides which models can be seen and chosen
    var isShown: Bool { canChat && output.contains(.text) }
}

extension Model {
    /// As the Android app and older versions saved it
    init?(saved: JSON) {
        guard let slug = saved["modelId"].string?.nonBlank else { return nil }
        self.init(slug: slug, name: saved["displayName"].string, id: saved["id"].string)
        input = saved["inputModalities", default: [.text]]
        output = saved["outputModalities", default: [.text]]
        abilities = saved["abilities", default: []]
        contextLength = saved["contextLength"].int ?? 0
    }
}
