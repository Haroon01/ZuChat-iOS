import Foundation

/// A model's name taken apart: `google/gemini-3.1-flash-lite` is Gemini 3.1 (Flash Lite) by Google.
/// Nothing here knows any models, so new ones come out right as well. OpenRouter's own name, "Google: Gemini 3.1 Flash Lite", is used where
/// there is one, as it has the right capitals; otherwise the id.
public struct ModelName: Sendable, Hashable {
    /// The part before the slash, the same for all models of a company
    public let key: String
    /// The company in OpenRouter's words, which its models may not all have
    let official: String?
    public let title: String
    /// The same without any brackets: "Gemini 3.1 Flash Lite"
    let plain: String
    /// What `plain` is made of
    let words: [Word]

    /// For a model that is no longer there, from the id or name saved with a message or in the statistics
    public static func title(slug: String?, name: String? = nil) -> String? {
        guard let name = name?.nonBlank ?? slug?.nonBlank else { return nil }
        let id = slug?.nonBlank ?? (name.contains(where: \.isWhitespace) ? "model" : name)
        return ModelName(slug: id.contains("/") ? id : "-/" + id, name: name)?.title ?? name
    }

    public init?(slug: String, name: String) {
        guard let cut = slug.firstIndex(of: "/") else { return nil }
        let id = slug[slug.index(after: cut)...]
        // OpenRouter marks names that always lead to the newest model with a ~
        let key = slug[..<cut].lowercased().drop { $0 == "~" }
        guard !key.isEmpty, id.contains(where: \.isLetter), !id.contains(where: { $0 == "/" || $0.isWhitespace }) else { return nil }
        self.key = String(key)
        let name = name.trimmed
        func letters(_ text: some StringProtocol) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let found: (title: String, words: [Word])
        if let colon = name.range(of: ": "), colon.lowerBound > name.startIndex, let title = Self.title(name[colon.upperBound...]) {
            official = String(name[..<colon.lowerBound])
            found = title
        } else if name.isEmpty || name == slug || name == id {
            official = nil
            let parts = id.split(separator: ":")
            guard let first = parts.first, let title = Self.title(first, tags: parts.dropFirst().map(String.init), isID: true) else { return nil }
            found = title
        } else if letters(name) == letters(id), let title = Self.title(name[...]) {
            official = nil
            found = title
        } else {
            // Somebody's own name for it
            official = nil
            (title, plain, words) = (name, name, [Word(text: name)])
            return
        }
        (title, words) = found
        plain = Self.join(words)
    }

    // MARK: Words

    struct Word: Sendable, Hashable {
        var text: String
        var isVersion = false, isDetail = false, isDate = false, isSize = false
    }

    private static func join(_ words: some Sequence<Word>) -> String { words.map(\.text).joined(separator: " ") }

    private static func title(_ text: Substring, tags: [String] = [], isID: Bool = false) -> (title: String, words: [Word])? {
        var text = text, tags = tags
        while text.last == ")", let open = text.lastIndex(of: "(") {
            tags.insert(String(text[text.index(after: open)...].dropLast()), at: 0)
            text = text[..<open]
            while text.last == " " { text.removeLast() }
        }
        let words = words(text, isID: isID)
        guard !words.isEmpty else { return nil }
        // The name goes up to its version. Without one it ends before the first word that only says which kind it is.
        let end = words.firstIndex(where: \.isVersion).map { $0 + 1 } ?? words.firstIndex(where: \.isDetail) ?? words.count
        let others = tags.map { Self.words($0[...], isID: isID) }.filter { !$0.isEmpty }, kinds = (end < words.count ? [Array(words[end...])] : []) + others
        // Without the brackets, a second name for the same model would only make the first one longer: "Nano Banana 2 (Gemini 3.1 Flash Image)"
        return (join(words[..<end]) + (kinds.isEmpty ? "" : " (\(kinds.map(join).joined(separator: ", ")))"), words + others.filter { !$0.contains(where: \.isVersion) }.joined())
    }

    private static func words(_ text: Substring, isID: Bool) -> [Word] {
        let parts = text.split { $0 == "-" || $0 == " " }.flatMap(apart)
        var words: [Word] = [], index = 0
        while index < parts.count {
            let part = parts[index], next = index + 1 < parts.count ? parts[index + 1] : "", third = index + 2 < parts.count ? parts[index + 2] : ""
            index += 1
            if let year = year(part), let month = month(next), let day = number(third, 2, 1...31) {
                words.append(Word(text: "\(day) \(month) \(year)", isDetail: true, isDate: true))
                index += 2
            } else if part.count == 8, let year = year(part.prefix(4)), let month = month(part.dropFirst(4).prefix(2)), let day = number(part.suffix(2), 2, 1...31) {
                words.append(Word(text: "\(day) \(month) \(year)", isDetail: true, isDate: true))
            } else if let month = month(part), let year = year(next) {
                words.append(Word(text: "\(month) \(year)", isDetail: true, isDate: true))
                index += 1
            } else if let month = month(part), let day = number(next, 2, 1...31) {
                words.append(Word(text: "\(day) \(month)", isDetail: true, isDate: true))
                index += 1
            } else if isID, part.count < 3, part.allSatisfy(isDigit), next.count == 1, next.allSatisfy(isDigit) {
                // An id can have no point: mistral-medium-3-5
                words.append(Word(text: "\(part).\(next)", isVersion: true))
                index += 1
            } else if part.count > 3, part.allSatisfy(isDigit) {
                words.append(Word(text: String(part), isDetail: true, isDate: true))
            } else if isSize(part) {
                words.append(Word(text: part.uppercased(), isDetail: true, isSize: true))
            } else {
                let isFirst = words.isEmpty
                words.append(Word(text: capital(part), isVersion: !isFirst && isVersion(part), isDetail: !isFirst && kinds.contains(part.lowercased())))
            }
        }
        return words
    }

    /// Qwen3.5 is two words
    private static func apart(_ part: Substring) -> [Substring] {
        let letters = part.prefix { $0.isLetter }, rest = part.dropFirst(letters.count).drop { $0 == "." }
        guard letters.count > 2 || letters.lowercased() == "hy", let first = rest.first, isDigit(first), rest.allSatisfy({ isDigit($0) || $0 == "." }) else { return [part] }
        return [letters, rest]
    }

    private static func isDigit(_ c: Character) -> Bool { "0"..."9" ~= c }

    private static func number(_ text: Substring, _ digits: Int, _ range: ClosedRange<Int>) -> Int? {
        guard text.count == digits, text.allSatisfy(isDigit), let value = Int(text), range.contains(value) else { return nil }
        return value
    }

    private static func year(_ text: Substring) -> Int? { number(text, 4, 2020...2099) }
    private static func month(_ text: Substring) -> String? {
        number(text, 2, 1...12).map { ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][$0 - 1] }
    }

    /// Digits with points in them, and what is left after those
    private static func digits(_ text: Substring) -> (Substring, Substring)? {
        let digits = text.prefix { isDigit($0) || $0 == "." }
        return digits.first.map(isDigit) == true ? (digits, text.dropFirst(digits.count)) : nil
    }

    /// 70B, 1.7B, A22B and 8x22B
    private static func isSize(_ part: Substring) -> Bool {
        let part = part.lowercased()
        guard let last = part.last, "bmt".contains(last) else { return false }
        let number = part.first == "a" || part.first == "e" ? part.dropFirst() : part[...]
        guard let (_, rest) = digits(number) else { return false }
        return rest.count == 1 || rest.first == "x" && digits(rest.dropFirst())?.1.count == 1
    }

    /// 5, 5.2, 4o, 4.6V, V3.1, K2, R1
    private static func isVersion(_ part: Substring) -> Bool {
        var part = part.lowercased()[...]
        if part.hasPrefix("mk") { part = part.dropFirst(2) } else if let first = part.first, "vkmrdxol".contains(first) { part = part.dropFirst() }
        guard let (number, rest) = digits(part) else { return false }
        return number.prefix { $0 != "." }.count < 3 && (rest.isEmpty || rest.count == 1 && rest.first!.isLetter)
    }

    /// Words that say which kind of a model it is rather than what it is called
    private static let kinds: Set = [
        "latest", "flash", "lite", "mini", "nano", "micro", "pro", "plus", "max", "ultra", "turbo", "fast", "air", "prime", "instruct", "it", "chat",
        "preview", "exp", "experimental", "thinking", "reasoning", "free", "vision", "edge", "high", "low", "beta", "batch",
    ]
    private static let known = [
        "gpt": "GPT", "glm": "GLM", "oss": "OSS", "vl": "VL", "tts": "TTS", "asr": "ASR", "stt": "STT", "lfm": "LFM", "ui": "UI", "rp": "RP", "tee": "TEE", "hd": "HD",
        "ai": "AI", "it": "Instruct", "exp": "Experimental", "deepseek": "DeepSeek", "minimax": "MiniMax", "mimo": "MiMo", "openai": "OpenAI", "openrouter": "OpenRouter",
        "xai": "xAI", "nvidia": "NVIDIA",
    ]

    /// Capitals that are there already are right
    private static func capital(_ part: Substring) -> String {
        let small = part.lowercased()
        guard part == small || small == "it" else { return String(part) }
        if let word = known[small] { return word }
        guard let first = small.first else { return "" }
        // 4o and o3 are written like this
        if small.last == "o" && isDigit(first) || first == "o" && small.dropFirst().first.map(isDigit) == true { return small }
        return small.count < 6 && small.contains(where: isDigit) ? small.uppercased() : first.uppercased() + small.dropFirst()
    }

    // MARK: Companies

    private static let companies = [
        "x-ai": "xAI", "z-ai": "Z.ai", "mistralai": "Mistral", "moonshotai": "Moonshot AI", "meta-llama": "Meta", "ibm-granite": "IBM", "bytedance-seed": "ByteDance", "rekaai": "Reka AI",
    ]

    /// Names that OpenRouter gives differently
    fileprivate static let fixed = ["x-ai": "xAI", "bytedance-seed": "ByteDance", "moonshotai": "Moonshot AI"]
    /// These come first, in this order
    fileprivate static let first = ["anthropic", "openai", "google", "deepseek", "qwen", "mistralai", "x-ai", "meta", "meta-llama"]
    /// Better known by their models than by OpenRouter's name for the company
    fileprivate static let familiar = ["anthropic": "Claude", "google": "Gemini", "x-ai": "Grok", "moonshotai": "Kimi"]

    static func company(_ key: String) -> String { companies[key] ?? key.split(separator: "-").map { capital($0) }.joined(separator: " ") }
}

/// The models of one company
public struct ModelFolder: Identifiable, Sendable {
    public struct Item: Identifiable, Sendable {
        public let model: Model
        public let title: String
        /// Under its company: "Claude Opus 5", "GPT 5"
        public let name: String
        /// Among models of other companies: "Claude Opus 5", "OpenAI GPT 5"
        public let full: String
        /// Everything it can be found by
        private let words: String
        public var id: ID { model.id }

        /// With the name it came with, when another one would look the same
        init(_ model: Model, of folder: ModelFolder?, isDouble: Bool = false) {
            self.model = model
            title = isDouble ? model.name : model.title
            if let folder, !isDouble {
                let plain = model.parts?.plain ?? title
                name = plain
                // Only where its name does not say whose it is
                full = [folder.familiar, folder.name].contains { (plain + " ").hasPrefix($0 + " ") } ? plain : "\(folder.name) \(plain)"
            } else { (name, full) = (title, title) }
            words = "\(model.slug)\n\(model.name)\n\(title)\n\(name)\n\(folder?.name ?? "")\n\(folder?.familiar ?? "")".lowercased()
        }

        /// Every word must be in the id, in one of the names or in the company
        func has(_ query: [String]) -> Bool { query.allSatisfy(words.contains) }
    }

    /// What it is called: "Anthropic"
    public let name: String
    /// What its models are called, where that is better known: "Claude". Its icon goes by this.
    public let familiar: String
    /// Of its first model
    public let key: String
    /// All its models, in OpenRouter's order
    public private(set) var items: [Item] = []
    /// Those to show first, the dearest first. All of them when there are no groups.
    public private(set) var main: [Item] = []
    /// The others, to be opened by their titles. None is empty.
    public private(set) var groups: [Group] = []
    /// Models whose names say no company
    public var isOther: Bool { key.isEmpty }
    public var id: String { isOther ? "" : name.lowercased() }
    /// Its place among the folders; the same for all that go by the alphabet
    private var rank: Int { ModelName.first.firstIndex(of: key) ?? ModelName.first.count }

    private init(company: String, key: String) {
        (name, familiar, self.key) = (company, ModelName.familiar[key] ?? company, key)
    }

    private mutating func fill(_ items: [Item]) {
        self.items = items
        (main, groups) = Self.grouped(items, of: key)
    }

    /// nil without any
    static func others(_ items: [Item]) -> ModelFolder? {
        guard !items.isEmpty else { return nil }
        var folder = ModelFolder(company: "Other", key: "")
        folder.fill(items)
        return folder
    }

    /// The folders, the best known companies first and then by the alphabet, and the models whose names say no company. Models keep their order.
    public static func sort(_ models: [Model]) -> (folders: [ModelFolder], others: [Item]) {
        var votes: [String: [String: Int]] = [:]
        for name in models.lazy.compactMap(\.parts) { if let official = name.official { votes[name.key, default: [:]][official, default: 0] += 1 } }
        let companies = votes.compactMapValues { $0.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key }.merging(ModelName.fixed) { $1 }
        var folders: [String: (folder: ModelFolder, models: [Model])] = [:], others: [Item] = []
        for model in models {
            guard let key = model.parts?.key else {
                others.append(Item(model, of: nil))
                continue
            }
            let company = companies[key] ?? ModelName.company(key)
            folders[company.lowercased(), default: (ModelFolder(company: company, key: key), [])].models.append(model)
        }
        let sorted = folders.values.map { folder, models in
            // Two that would look the same keep the names they came with
            let counts = Dictionary(grouping: models) { $0.parts?.plain ?? $0.title }.mapValues(\.count)
            var folder = folder
            folder.fill(models.map { Item($0, of: folder, isDouble: counts[$0.parts?.plain ?? $0.title] != 1) })
            return folder
        }
        return (sorted.sorted { $0.rank == $1.rank ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.rank < $1.rank }, others)
    }

    public func matching(_ query: String) -> [Item] {
        let words = Self.words(query)
        return items.filter { $0.has(words) }
    }

    static func words(_ query: String) -> [String] { query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init) }
}
