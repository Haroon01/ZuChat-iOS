import Foundation

/// How long a provider keeps the beginning of a chat, which costs a fraction when it is sent again. Writing it down costs more than sending it:
/// 1.25 times as much for five minutes, twice as much for an hour. Each use starts the time anew.
public enum Caching: String, Sendable, CaseIterable, JSONField {
    case off, short = "5m", long = "1h"

    public var title: String {
        switch self {
        case .off: "Off"
        case .short: "5 minutes"
        case .long: "1 hour"
        }
    }

    var seconds: Double {
        switch self {
        case .off: 0
        case .short: 300
        case .long: 3600
        }
    }
}

extension Settings {
    /// For assistants without their own
    public var caching: Caching {
        get { raw["iosPromptCaching", default: .short] } set { raw["iosPromptCaching", default: .short] = newValue }
    }

    public func caching(of assistant: Assistant) -> Caching { assistant.caching ?? caching }
}

extension Assistant {
    /// nil goes by the settings of the app
    public var caching: Caching? {
        get { raw["iosPromptCaching", as: Caching.self] } set { raw["iosPromptCaching", as: Caching.self] = newValue }
    }
}

/// Most providers keep prompts by themselves. Some only do it up to the places that are marked, at most four of them.
enum CacheMarks {
    /// OpenRouter marks the end of a request by itself when asked to, wherever that is
    case claude
    /// Only known to work in text of the instructions and the user, and only for five minutes
    case qwen
}

extension Model {
    /// nil for models that need none. See https://openrouter.ai/docs/guides/best-practices/prompt-caching
    var cacheMarks: CacheMarks? {
        switch slug.drop(while: { $0 == "~" }).split(separator: "/").first {
        case "anthropic": .claude
        // Those that can have a price for it in OpenRouter's list
        case "qwen" where price?.writesCache == true: .qwen
        default: nil
        }
    }

    /// How long a marked beginning stays with this model
    func life(_ caching: Caching) -> Caching {
        switch cacheMarks {
        case nil: .off
        case .claude: caching
        case .qwen: caching == .off ? .off : .short
        }
    }
}

extension JSON {
    /// Marks the instructions, which other chats begin with too, and the last two things the user said: what was sent the last time
    /// ends with the first of them, and the next request finds the second one.
    mutating func markForCache(_ model: Model, _ caching: Caching) {
        guard let marks = model.cacheMarks, caching != .off, var messages = self["messages"].array else { return }
        let life = model.life(caching), marker: JSON = life == .long ? ["type": "ephemeral", "ttl": "1h"] : ["type": "ephemeral"]
        func isUser(_ index: Int) -> Bool { messages.indices.contains(index) && messages[index]["role"].string == "user" }
        var places = messages.indices.filter { isUser($0) && !isUser($0 + 1) }.suffix(2)
        if marks == .claude {
            set("cache_control", marker)
            // That is where OpenRouter puts it
            if places.last == messages.indices.last { places = places.dropLast() }
            places = places.suffix(1)
        }
        if messages.first?["role"].string == "system" { places = [0] + places }
        for index in places { messages[index].markText(marker) }
        set("messages", .array(messages))
    }

    /// At its last text. An empty one is refused.
    private mutating func markText(_ marker: JSON) {
        var parts = self["content"].array ?? self["content"].string.map { [["type": "text", "text": .string($0)]] } ?? []
        guard let index = parts.lastIndex(where: { $0["text"].string?.isBlank == false }) else { return }
        parts[index].set("cache_control", marker)
        set("content", .array(parts))
    }
}
