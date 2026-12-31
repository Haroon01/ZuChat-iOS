import Foundation

public enum Avatar: Sendable, Hashable, JSONConvertible, JSONField {
    case none
    case emoji(String)
    case image(String)

    // Android keeps the names of the original app here so that old backups still load
    private static let prefix = "me.rerere.rikkahub.data.model.Avatar."

    public init(json: JSON) {
        switch json["type"].string?.split(separator: ".").last {
        case "Emoji": self = .emoji(json["content"].string ?? "")
        case "Image": self = .image(json["url"].string ?? "")
        default: self = .none
        }
    }

    public var json: JSON {
        switch self {
        case .none: ["type": .string(Self.prefix + "Dummy")]
        case .emoji(let e): ["type": .string(Self.prefix + "Emoji"), "content": .string(e)]
        case .image(let u): ["type": .string(Self.prefix + "Image"), "url": .string(u)]
        }
    }
}

public struct Tag: JSONBacked, Identifiable {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init(name: String) { raw = ["id": .string(newID()), "name": .string(name)] }
    public var id: ID { raw["id", default: ""] }
    public var name: String { get { raw["name", default: ""] } set { raw["name", default: ""] = newValue } }
}

public enum LocalTool: String, Sendable, CaseIterable, JSONField {
    case javascript = "javascript_engine", time = "time_info", clipboard, askUser = "ask_user"
    case calendar, chart = "chart_display"
    public init?(field: JSON) { self.init(rawValue: field["type"].string ?? "") }
    public var field: JSON { ["type": .string(rawValue)] }
}

public enum RegexScope: String, Sendable, CaseIterable, JSONField { case user = "USER", assistant = "ASSISTANT" }

public struct RegexRule: JSONBacked, Identifiable {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init() { raw = ["id": .string(newID())] }
    public var id: ID { raw["id", default: ""] }
    public var name: String { get { raw["name", default: ""] } set { raw["name", default: ""] = newValue } }
    public var enabled: Bool { get { raw["enabled", default: true] } set { raw["enabled", default: true] = newValue } }
    public var find: String { get { raw["findRegex", default: ""] } set { raw["findRegex", default: ""] = newValue } }
    public var replacement: String {
        get { raw["replaceString", default: ""] } set { raw["replaceString", default: ""] = newValue }
    }
    public var scopes: [RegexScope] {
        get { raw["affectingScope", default: []] } set { raw["affectingScope", default: []] = newValue }
    }
    public var visualOnly: Bool {
        get { raw["visualOnly", default: false] } set { raw["visualOnly", default: false] = newValue }
    }
}

public struct Assistant: JSONBacked, Identifiable {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init(name: String = "", id: ID = newID()) { raw = ["id": .string(id), "name": .string(name)] }
    /// One that did not exist before. It can ask questions, which those made earlier only do when it was turned on.
    public static func new(_ name: String = "", id: ID = newID()) -> Assistant {
        var assistant = Assistant(name: name, id: id)
        assistant.localTools = [.time, .askUser]
        return assistant
    }

    public var id: ID { get { raw["id", default: ""] } set { raw["id", default: ""] = newValue } }
    /// nil follows the default chat model
    public var modelID: ID? {
        get { raw["chatModelId", as: ID.self] } set { raw["chatModelId", as: ID.self] = newValue }
    }
    public var name: String { get { raw["name", default: ""] } set { raw["name", default: ""] = newValue } }
    public var title: String { name.nonBlank ?? "Default Assistant" }
    public var avatar: Avatar { get { raw["avatar", default: .none] } set { raw["avatar", default: .none] = newValue } }
    public var usesOwnAvatar: Bool {
        get { raw["useAssistantAvatar", default: false] } set { raw["useAssistantAvatar", default: false] = newValue }
    }
    public var tags: [ID] { get { raw["tags", default: []] } set { raw["tags", default: []] = newValue } }
    public var systemPrompt: String {
        get { raw["systemPrompt", default: ""] } set { raw["systemPrompt", default: ""] = newValue }
    }
    /// The questions that the instructions are made of
    public var setup: Setup {
        get { raw["iosSetup", default: Setup()] } set { raw["iosSetup", default: newValue] = newValue }
    }
    /// The instructions are `systemPrompt`, word for word. So they are where some were written before there were questions.
    public var writesOwn: Bool {
        get { raw["iosWritesOwn", default: !systemPrompt.isBlank] } set { raw["iosWritesOwn", default: false] = newValue }
    }
    /// What is sent
    public var instructions: String { writesOwn ? systemPrompt : setup.text }
    public var temperature: Double? {
        get { raw["temperature", as: Double.self] } set { raw["temperature", as: Double.self] = newValue }
    }
    public var topP: Double? { get { raw["topP", as: Double.self] } set { raw["topP", as: Double.self] = newValue } }
    /// In tokens, and 0 for as much as the model can take. nil goes by the settings of the app.
    public var contextWindow: Int? {
        get { raw["iosContextWindow", as: Int.self] } set { raw["iosContextWindow", as: Int.self] = newValue }
    }
    public var maxTokens: Int? { get { raw["maxTokens", as: Int.self] } set { raw["maxTokens", as: Int.self] = newValue } }
    public var streams: Bool {
        get { raw["streamOutput", default: true] } set { raw["streamOutput", default: true] = newValue }
    }
    public var memory: Bool {
        get { raw["enableMemory", default: false] } set { raw["enableMemory", default: false] = newValue }
    }
    public var sharedMemory: Bool {
        get { raw["useGlobalMemory", default: false] } set { raw["useGlobalMemory", default: false] = newValue }
    }
    /// Only this app has it. The same switch exists for the whole app in `Display`.
    public var privateKeyboard: Bool {
        get { raw["iosPrivateKeyboard", default: false] } set { raw["iosPrivateKeyboard", default: false] = newValue }
    }
    /// Only this app has it: opens with Face ID, and keeps its chats and memories to itself
    public var isPrivate: Bool {
        get { raw["iosPrivate", default: false] } set { raw["iosPrivate", default: false] = newValue }
    }
    /// How long after their last message the chats of a private assistant are deleted. nil keeps them.
    public var chatLife: ChatLife? {
        get { raw["iosChatLife", as: ChatLife.self] } set { raw["iosChatLife", as: ChatLife.self] = newValue }
    }
    public var autoMemory: Bool {
        get { raw["autoConsolidateMemory", default: true] }
        set { raw["autoConsolidateMemory", default: true] = newValue }
    }
    public var recentChats: Bool {
        get { raw["enableRecentChatsReference", default: false] }
        set { raw["enableRecentChatsReference", default: false] = newValue }
    }
    public var template: String {
        get { raw["messageTemplate", default: "{{ message }}"] } set { raw["messageTemplate", default: ""] = newValue }
    }
    public var presets: [Message] {
        get { raw["presetMessages", default: []] } set { raw["presetMessages", default: []] = newValue }
    }
    public var regexes: [RegexRule] { get { raw["regexes", default: []] } set { raw["regexes", default: []] = newValue } }
    public var reasoning: ReasoningLevel {
        get { raw["reasoningLevel", default: .auto] } set { raw["reasoningLevel", default: .auto] = newValue }
    }
    public var localTools: [LocalTool] {
        get { raw["localTools", default: [.time]] } set { raw["localTools", default: []] = newValue }
    }
    public var background: String? {
        get { raw["background", as: String.self] } set { raw["background", as: String.self] = newValue }
    }
    public var backgroundOpacity: Double {
        get { raw["backgroundOpacity", default: 1] } set { raw["backgroundOpacity", default: 1] = newValue }
    }
    public var gradient: Bool {
        get { raw["useGradientBackground", default: false] }
        set { raw["useGradientBackground", default: false] = newValue }
    }
    public var timeReminder: Bool {
        get { raw["enableTimeReminder", default: false] } set { raw["enableTimeReminder", default: false] = newValue }
    }
    public var timeReminderMinutes: Int {
        get { raw["timeReminderIntervalMinutes", default: 60] }
        set { raw["timeReminderIntervalMinutes", default: 60] = newValue }
    }
    public var allowsChatPrompt: Bool {
        get { raw["allowConversationSystemPrompt", default: false] }
        set { raw["allowConversationSystemPrompt", default: false] = newValue }
    }

    public static let sharedMemoryID = "__global__"
    /// Which memory store this assistant uses
    public var memoryID: ID { sharedMemory && !isPrivate ? Self.sharedMemoryID : id }

    public static let defaultID: ID = "0950e2dc-9bd5-4801-afa3-aa887aa36b4e"
    public static let builtIn: [Assistant] = [
        .new(id: defaultID),
        {
            var assistant = Assistant.new("Sample Assistant", id: "3d47790c-c415-4b90-9388-751128adb0a0")
            assistant.systemPrompt = """
                You are a helpful assistant, called {{char}}, based on model {{model_name}}.

                ## Info
                - Date: {{cur_date}}
                - Locale: {{locale}}
                - Timezone: {{timezone}}
                - Device Info: {{device_info}}
                - System Version: {{system_version}}
                - User Nickname: {{user}}

                ## Hint
                - If the user does not specify a language, reply in the user's primary language.
                - Remember to use Markdown syntax for formatting, and use latex for mathematical expressions.
                """
            return assistant
        }(),
    ]
}

/// The times after which the chats of a private assistant can be deleted
public enum ChatLife: String, Sendable, CaseIterable, JSONField {
    case hour, day, week
    public var seconds: TimeInterval {
        switch self {
        case .hour: 3600
        case .day: 86400
        case .week: 7 * 86400
        }
    }
}

public enum ChatFont: String, Sendable, CaseIterable, JSONField { case system = "default", serif, monospace, custom }
public enum ChatSort: String, Sendable, CaseIterable, JSONField { case updated = "update_time", created = "create_time" }
public enum ScrollMode: String, Sendable, CaseIterable, JSONField { case pin = "pin_message", follow = "follow_reply" }
public enum ThinkingStyle: String, Sendable, CaseIterable, JSONField { case card, text }

public struct Display: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }

    public var avatar: Avatar {
        get { raw["userAvatar", default: .none] } set { raw["userAvatar", default: .none] = newValue }
    }
    public var nickname: String {
        get { raw["userNickname", default: ""] } set { raw["userNickname", default: ""] = newValue }
    }
    public var showsUserAvatar: Bool {
        get { raw["showUserAvatar", default: true] } set { raw["showUserAvatar", default: true] = newValue }
    }
    /// An own key: replies are grey bubbles here unless that is turned off, whatever the Android app does
    public var replyBubble: Bool {
        get { raw["iosReplyBubble", default: true] } set { raw["iosReplyBubble", default: true] = newValue }
    }
    /// Sent messages are green, as texts are in Messages, instead of blue
    public var greenBubbles: Bool {
        get { raw["iosGreenBubbles", default: false] } set { raw["iosGreenBubbles", default: false] = newValue }
    }
    /// Dark mode is a neutral dark grey instead of black
    public var greyDark: Bool {
        get { raw["iosGreyDark", default: false] } set { raw["iosGreyDark", default: false] = newValue }
    }
    public var splitsBubbles: Bool {
        get { raw["splitAssistantBubbleByParagraph", default: false] }
        set { raw["splitAssistantBubbleByParagraph", default: false] = newValue }
    }
    public var highlightsQuotes: Bool {
        get { raw["enableQuoteHighlight", default: false] } set { raw["enableQuoteHighlight", default: false] = newValue }
    }
    public var showsModelIcon: Bool {
        get { raw["showModelIcon", default: false] } set { raw["showModelIcon", default: false] = newValue }
    }
    public var showsModelName: Bool {
        get { raw["showModelName", default: false] } set { raw["showModelName", default: false] = newValue }
    }
    public var showsTime: Bool {
        get { raw["showDateTimeInMessage", default: false] }
        set { raw["showDateTimeInMessage", default: false] = newValue }
    }
    public var showsTokens: Bool {
        get { raw["showTokenUsage", default: true] } set { raw["showTokenUsage", default: true] = newValue }
    }
    /// The size and cost of the chat under its title
    public var showsContext: Bool {
        get { raw["showContextInHeader", default: true] } set { raw["showContextInHeader", default: true] = newValue }
    }
    public var thinkingStyle: ThinkingStyle {
        get { raw["chainOfThoughtStyle", default: .card] } set { raw["chainOfThoughtStyle", default: .card] = newValue }
    }
    public var showsJumper: Bool {
        get { raw["showMessageJumper", default: true] } set { raw["showMessageJumper", default: true] = newValue }
    }
    public var jumperOnLeft: Bool {
        get { raw["messageJumperOnLeft", default: false] } set { raw["messageJumperOnLeft", default: false] = newValue }
    }
    public var fontScale: Double {
        get { raw["fontSizeRatio", default: 1] } set { raw["fontSizeRatio", default: 1] = newValue }
    }
    public var haptics: Bool {
        get { raw["enableMessageGenerationHapticEffect", default: false] }
        set { raw["enableMessageGenerationHapticEffect", default: false] = newValue }
    }
    public var notifies: Bool {
        get { raw["enableNotificationOnMessageGeneration", default: false] }
        set { raw["enableNotificationOnMessageGeneration", default: false] = newValue }
    }
    public var codeWraps: Bool {
        get { raw["codeBlockAutoWrap", default: false] } set { raw["codeBlockAutoWrap", default: false] = newValue }
    }
    public var codeCollapses: Bool {
        get { raw["codeBlockAutoCollapse", default: false] }
        set { raw["codeBlockAutoCollapse", default: false] = newValue }
    }
    public var codeLineNumbers: Bool {
        get { raw["showLineNumbers", default: false] } set { raw["showLineNumbers", default: false] = newValue }
    }
    public var pastesAsFile: Bool {
        get { raw["pasteLongTextAsFile", default: false] } set { raw["pasteLongTextAsFile", default: false] = newValue }
    }
    public var pasteThreshold: Int {
        get { raw["pasteLongTextThreshold", default: 1000] }
        set { raw["pasteLongTextThreshold", default: 1000] = newValue }
    }
    public var sendsOnReturn: Bool {
        get { raw["sendOnEnter", default: false] } set { raw["sendOnEnter", default: false] = newValue }
    }
    /// Only this app has it: no autocorrect or suggestions. iOS has no documented way to stop only the learning.
    public var privateKeyboard: Bool {
        get { raw["iosPrivateKeyboard", default: false] } set { raw["iosPrivateKeyboard", default: false] = newValue }
    }
    public var scrollMode: ScrollMode {
        get { raw["chatScrollMode", default: .follow] } set { raw["chatScrollMode", default: .follow] = newValue }
    }
    public var maths: Bool {
        get { raw["enableLatexRendering", default: true] } set { raw["enableLatexRendering", default: true] = newValue }
    }
    public var font: ChatFont {
        get { raw["chatFontFamily", default: .system] } set { raw["chatFontFamily", default: .system] = newValue }
    }
    public var fontPath: String {
        get { raw["chatCustomFontPath", default: ""] } set { raw["chatCustomFontPath", default: ""] = newValue }
    }
    public var fontName: String {
        get { raw["chatCustomFontName", default: ""] } set { raw["chatCustomFontName", default: ""] = newValue }
    }
    public var sort: ChatSort {
        get { raw["conversationSortOrder", default: .updated] }
        set { raw["conversationSortOrder", default: .updated] = newValue }
    }
}

public struct BackupReminder: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public var enabled: Bool { get { raw["enabled", default: false] } set { raw["enabled", default: false] = newValue } }
    public var days: Int { get { raw["intervalDays", default: 7] } set { raw["intervalDays", default: 7] = newValue } }
    public var lastBackup: Int {
        get { raw["lastBackupTime", default: 0] } set { raw["lastBackupTime", default: 0] = newValue }
    }
}

/// The look of the iOS app beyond the colours of iOS
public struct Palette: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    /// From clear to solid. At `usualGlass` it is the normal glass of iOS.
    public var glassOpacity: Double { get { raw["glassOpacity", default: Self.usualGlass] } set { raw["glassOpacity", default: Self.usualGlass] = newValue } }
    public static let usualGlass = 0.25
}

public struct Settings: JSONBacked {
    public var raw: JSON
    public init(raw: JSON) { self.raw = raw }
    public init() { self = Settings(raw: [:]).normalized() }

    public static let compressRange = 0.5...0.95

    public var palette: Palette {
        get { raw["iosPalette", default: Palette(raw: [:])] } set { raw["iosPalette", default: newValue] = newValue }
    }
    public var display: Display {
        get { raw["displaySetting", default: Display(raw: [:])] } set { raw["displaySetting", default: newValue] = newValue }
    }
    public var favourites: [ID] {
        get { raw["favoriteModels", default: []] } set { raw["favoriteModels", default: []] = newValue }
    }
    public var chatModelID: ID { get { raw["chatModelId", default: ""] } set { raw["chatModelId", default: ""] = newValue } }
    public var fastModelID: ID { get { raw["fastModelId", default: ""] } set { raw["fastModelId", default: ""] = newValue } }
    /// Apple's model on the iPhone writes the titles. It does nothing else, so `fastModelID` does not count then.
    public var titlesOnDevice: Bool {
        get { raw["iosTitlesOnDevice", default: false] } set { raw["iosTitlesOnDevice", default: false] = newValue }
    }
    public var fastReasoning: ReasoningLevel {
        get { raw["fastModelReasoningLevel", default: .auto] }
        set { raw["fastModelReasoningLevel", default: .auto] = newValue }
    }
    public var memoryModelID: ID? {
        get { raw["memoryModelId", as: ID.self] } set { raw["memoryModelId", as: ID.self] = newValue }
    }
    public var memoryReasoning: ReasoningLevel {
        get { raw["memoryModelReasoningLevel", default: .auto] }
        set { raw["memoryModelReasoningLevel", default: .auto] = newValue }
    }
    /// Above the message box, below so many dollars
    public var warnsOfLowCredit: Bool {
        get { raw["iosWarnsOfLowCredit", default: true] } set { raw["iosWarnsOfLowCredit", default: true] = newValue }
    }
    public var lowCredit: Double {
        get { raw["iosLowCredit", default: 1] } set { raw["iosLowCredit", default: 1] = newValue }
    }
    public var autoTitle: Bool {
        get { raw["enableAutoTitle", default: true] } set { raw["enableAutoTitle", default: true] = newValue }
    }
    public var titlePrompt: String {
        get { raw["titlePrompt", default: Prompts.title] } set { raw["titlePrompt", default: ""] = newValue }
    }
    /// For what sorts and saves memories
    public var memoryPrompt: String {
        get { raw["iosMemoryPrompt", default: Prompts.memory] }
        // Not kept when it is the usual one, so that a better one can come with an update
        set { raw["iosMemoryPrompt", as: String.self] = newValue == Prompts.memory ? nil : newValue }
    }
    /// Whether the first open is over. nil until the app has looked if there is anything in it.
    public var isWelcomed: Bool? {
        get { raw["iosWelcomed", as: Bool.self] } set { raw["iosWelcomed", as: Bool.self] = newValue }
    }
    /// In tokens, for assistants without their own. 0 is as much as the model can take.
    public var contextWindow: Int {
        get { raw["iosContextWindow", default: 0] } set { raw["iosContextWindow", default: 0] = newValue }
    }
    public var autoCompress: Bool {
        get { raw["enableAutoCompress", default: true] } set { raw["enableAutoCompress", default: true] = newValue }
    }
    public var compressThreshold: Double {
        get { raw["autoCompressThreshold", default: 0.8] } set { raw["autoCompressThreshold", default: 0.8] = newValue }
    }
    public var assistantID: ID {
        get { raw["assistantId", default: Assistant.defaultID] } set { raw["assistantId", default: ""] = newValue }
    }
    /// The one to open on when the app starts. nil is the one used last.
    public var startAssistantID: ID? {
        get { raw["iosStartAssistantId", as: ID.self] } set { raw["iosStartAssistantId", as: ID.self] = newValue }
    }
    /// Never a private one, unless there are no others
    public var startAssistant: Assistant {
        let open = assistants.filter { !$0.isPrivate }
        return open.first { $0.id == startAssistantID } ?? open.first { $0.id == assistantID } ?? open.first ?? assistant
    }
    public func isPrivate(_ id: ID?) -> Bool { assistants.contains { $0.id == id && $0.isPrivate } }
    /// Those whose chats a search across all assistants looks at. nil is all of them.
    public var searchedAssistants: [ID]? { assistants.contains(where: \.isPrivate) ? assistants.filter { !$0.isPrivate }.map(\.id) : nil }
    /// The key of OpenRouter
    public var apiKey: String {
        get { account["apiKey"].string ?? "" }
        set {
            var account = self.account
            account.set("apiKey", .string(newValue))
            raw.set("providers", [account])
        }
    }
    /// OpenRouter as the Android app saves it: the only one in its list of providers
    private var account: JSON { raw["providers"][0] }
    public var assistants: [Assistant] {
        get { raw["assistants", default: []] } set { raw["assistants", default: []] = newValue }
    }
    public var tags: [Tag] { get { raw["assistantTags", default: []] } set { raw["assistantTags", default: []] = newValue } }
    public var backupReminder: BackupReminder {
        get { raw["backupReminderConfig", default: BackupReminder(raw: [:])] }
        set { raw["backupReminderConfig", default: newValue] = newValue }
    }

    // MARK: Lookups

    public var assistant: Assistant { assistants.first { $0.id == assistantID } ?? assistants.first ?? Assistant.builtIn[0] }
    /// Whether typing in the chats and pages of an assistant should be without autocorrect
    public func usesPrivateKeyboard(for id: ID?) -> Bool {
        display.privateKeyboard || assistants.contains { $0.id == id && $0.privateKeyboard }
    }

    public func assistant(_ id: ID) -> Assistant { assistants.first { $0.id == id } ?? assistant }

    /// Models that older versions and the Android app saved have ids of their own, which chats and assistants still use
    func savedModel(_ id: ID) -> JSON? { account["models"].array?.first { $0["id"].string == id } }

    public mutating func update(_ assistant: Assistant) {
        assistants = assistants.map { $0.id == assistant.id ? assistant : $0 }
    }

    /// Fills in what is missing, and drops duplicates, references to deleted things and all providers but OpenRouter
    public func normalized() -> Settings {
        var s = self
        s.raw.set("providers", [OpenRouter.account(among: raw["providers"].array ?? [])])
        var known = Set<ID>()
        let assistants = self.assistants.filter { known.insert($0.id).inserted }
        s.assistants = assistants.isEmpty ? Assistant.builtIn : assistants
        if !s.assistants.contains(where: { $0.id == s.assistantID }) { s.assistantID = s.assistants[0].id }
        // Models of other providers are gone: what used them goes back to the default
        func isKnown(_ id: ID) -> Bool { id.contains("/") || s.savedModel(id) != nil }
        s.favourites = favourites.filter(isKnown)
        if !isKnown(chatModelID) { s.chatModelID = "" }
        if !isKnown(fastModelID) { s.fastModelID = "" }
        if let id = memoryModelID, !isKnown(id) { s.memoryModelID = nil }
        for i in s.assistants.indices { if let id = s.assistants[i].modelID, !isKnown(id) { s.assistants[i].modelID = nil } }
        s.compressThreshold = min(max(compressThreshold, Self.compressRange.lowerBound), Self.compressRange.upperBound)
        return s
    }
}
