import Foundation
import Testing
@testable import ZuChatCore

/// The rules of docs/model-grouping.md. The real names are those of OpenRouter's public list of 2 January 2027, without its batch variants.
struct ModelGroupTests {
    /// The list as it comes from OpenRouter, with an entry for each line: id, name, date, what it makes and its two prices
    private static func list(_ lines: some Sequence<Substring>) throws -> ModelList {
        let entries = lines.map { line -> [String: Any] in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            return ["id": parts[0], "name": parts[1], "created": Int(parts[2])!, "architecture": ["input_modalities": ["text"], "output_modalities": parts[3].split(separator: "+").map(String.init)],
                    "pricing": ["prompt": parts[4], "completion": parts[5]], "endpoints": ["/api/v1/chat/completions"]]
        }
        return try ModelList(JSONSerialization.data(withJSONObject: ["data": entries]), checked: .now)
    }

    private static func real() throws -> ModelList {
        let file = try #require(Bundle.module.url(forResource: "models", withExtension: "txt", subdirectory: "Fixtures"))
        return try list(String(contentsOf: file, encoding: .utf8).split(separator: "\n"))
    }

    private static func folder(_ models: [(String, String)], created: [Int] = []) throws -> ModelFolder {
        let lines = models.enumerated().map { "\($1.0)|\($1.1)|\(created.isEmpty ? 1000 - $0 : created[$0])|text|0.000001|0.000002"[...] }
        return try #require(try list(lines).folders.first)
    }

    private static func names(_ folder: ModelFolder, _ kind: ModelFolder.Group.Kind) -> [String] { folder.groups.first { $0.kind == kind }?.items.map(\.name) ?? [] }

    /// What is open for each company, the dearest first
    @Test(arguments: [
        ("Anthropic", ["Claude Mythos 5.2", "Claude Fable 5.2", "Claude Opus 5.6", "Claude Sonnet 5.6", "Claude Haiku 5.5"]),
        ("OpenAI", ["GPT 6.2 Cyber", "GPT 6.3 Astra", "GPT 6.2 Astra Pro", "GPT 6.2 Sol", "GPT 6.2 Sol Pro", "GPT 6.1 Terra", "GPT 6.1 Terra Pro", "GPT 6 Luna", "GPT 6 Luna Pro"]),
        ("Google", ["Gemini 4 Argon", "Gemini 4 Carbon", "Gemini 4 Hydrogen", "Gemini 4 Neon", "Gemini 3.8 Flash", "Gemini 3.5 Flash Lite", "Gemini 3.1 Pro Preview", "Gemini 3.1 Pro Preview Custom Tools"]),
        ("DeepSeek", ["DeepSeek V4.1 Flash 1214", "DeepSeek V4.1 Flash 1214 TEE", "DeepSeek V4 Flash Vision Exp", "DeepSeek V4 Pro 0813"]),
        ("Qwen", ["Qwen 4 Max", "Qwen 3.8 Flash", "Qwen 3.8 Max Prime", "Qwen 3.8 Omni Flash", "Qwen 3.7 Plus", "Qwen 3 Coder Flash", "Qwen 3 Coder Next", "Qwen 3 Coder Next TEE"]),
        ("Mistral", ["Mistral 5 Flash", "Mistral 5 Nano", "Mistral Large 4", "Mistral Medium 3.5", "Mistral Small 4"]),
        ("xAI", ["Grok 4.7", "Grok 4.20 Multi Agent"]),
        ("Meta", ["Muse Ember 1.1", "Muse Glimmer 1.5", "Muse Glimmer 1.5 TEE", "Muse Spark 1.3"]),
        ("Moonshot AI", ["Kimi K3", "Kimi K3.1 Pro", "Kimi K3.1 Pro TEE", "Kimi K3.2 Flash"]),
        ("Z.ai", ["GLM 5.4", "GLM 5.4 TEE", "GLM 5.3 Flash", "GLM 5.3 Flash TEE", "GLM 5.3 FlashX", "GLM 5.3 FlashX Legal", "GLM 5.3 Prime"]),
    ])
    func theMainModels(_ company: String, _ main: [String]) throws {
        let folder = try #require(try Self.real().folders.first { $0.name == company })
        #expect(Set(folder.main.map(\.name)) == Set(main) && folder.main.count == main.count, "\(folder.main.map(\.name))")
        // Every model is in one place, and the groups come in the same order everywhere
        let folded = folder.groups.flatMap(\.items)
        #expect(Set((folder.main + folded).map(\.id)) == Set(folder.items.map(\.id)) && folder.main.count + folded.count == folder.items.count)
        #expect(folder.groups.map(\.kind) == ModelFolder.Group.Kind.allCases.filter { kind in folder.groups.contains { $0.kind == kind } })
        #expect(folder.groups.allSatisfy { !$0.items.isEmpty })
        for item in folded { #expect(folder.isFolded(item.model)) }
        for item in folder.main { #expect(!folder.isFolded(item.model)) }
    }

    @Test func whatIsFolded() throws {
        let folders = Dictionary(uniqueKeysWithValues: try Self.real().folders.map { ($0.name, $0) })
        func names(_ company: String, _ kind: ModelFolder.Group.Kind) throws -> [String] { Self.names(try #require(folders[company]), kind) }
        #expect(try names("Google", .media) == ["Lyria 4", "Nano Banana 3", "Gemini Omni 1.2 Flash", "Gemini Omni 1.1 Flash", "Nano Banana 2.1", "Nano Banana 2 Lite", "Nano Banana 2", "Nano Banana Pro",
                                               "Lyria 3 Pro Preview", "Lyria 3 Clip Preview", "Nano Banana"])
        #expect(try names("Google", .previous) == ["Gemini 3.7 Flash", "Gemini 3.6 Flash", "Gemini 3.5 Flash", "Gemini 3.1 Flash Lite", "Gemini 3 Flash Preview", "Gemini 2.5 Flash Lite"])
        let google = try names("Google", .other)
        #expect(google.contains("Gemini Helium") && google.contains("Gemini Helium Latest") && google.contains("Gemma 4 31B Free") && google.contains("Gemma 2 27B"))
        #expect(try names("OpenAI", .media) == ["GPT 5.4 Image 2", "GPT Audio", "GPT Audio Mini"])
        let old = try names("OpenAI", .previous)
        #expect(old.contains("GPT 6.2 Astra") && old.contains("GPT 5.5 Pro") && old.contains("GPT 4o 20 Nov 2024") && old.contains("GPT 5.1 Codex Max"))
        #expect(try names("OpenAI", .other).allSatisfy { $0.hasSuffix("Latest") || $0.hasPrefix("GPT OSS") })
        // One after the other of the same version, and what was never named after its family
        #expect(try names("DeepSeek", .previous).contains("DeepSeek V4.1 Flash 1017 TEE") && names("DeepSeek", .other).contains("R1 0528"))
        #expect(try names("xAI", .previous) == ["Grok 4.6", "Grok 4.5", "Grok 4.3", "Grok 4.20"])
        #expect(try names("Z.ai", .previous).contains("GLM 5V Turbo"))
        #expect(try names("Meta", .other).contains("Llama 4 Maverick") && names("Meta", .other).contains("Muse Glimmer 30B") && names("Meta", .other).contains("Muse Ember"))
        #expect(try names("Mistral", .other).contains("Mistral Nemo TEE") && names("Mistral", .other).contains("Ministral 3 14B 2512"))
        // Five models, and a company that the app does not know
        for plain in ["MiniMax", "Cohere"] {
            let folder = try #require(folders[plain])
            #expect(folder.groups.isEmpty && folder.main.map(\.id) == folder.items.map(\.id))
        }
    }

    /// The dearest first, as the names do not tell how large a model is. Without a price it comes last, and a variant directly after its model.
    @Test func theOrderOfTheMainModels() throws {
        let list = try Self.list([
            "google/gemini-4-a|Google: Gemini 4 A|9|text|0.000001|0.000001", "google/gemini-4-b|Google: Gemini 4 B|8|text|-1|-1", "google/gemini-4-c:free|Google: Gemini 4 C (free)|7|text|0|0",
            "google/gemini-4-c|Google: Gemini 4 C|6|text|0.000003|0.000001", "google/gemini-4-d|Google: Gemini 4 D|5|text|0.000001|0.00009", "google/gemini-4-e|Google: Gemini 4 E|4|text|0.000001|0.000001",
        ])
        #expect(list.folders[0].main.map(\.name) == ["Gemini 4 D", "Gemini 4 C", "Gemini 4 C Free", "Gemini 4 A", "Gemini 4 E", "Gemini 4 B"])
        let google = try #require(try Self.real().folders.first { $0.name == "Google" })
        let pro = try #require(google.main.firstIndex { $0.name == "Gemini 3.1 Pro Preview" })
        #expect(google.main[pro + 1].name == "Gemini 3.1 Pro Preview Custom Tools")
    }

    /// A variant never takes the place of its model, whichever is listed first, and stands for itself when its model is not there
    @Test func variants() throws {
        let folder = try Self.folder([("x-ai/grok-5:free", "xAI: Grok 5 (free)"), ("x-ai/grok-5", "xAI: Grok 5"), ("x-ai/grok-4", "xAI: Grok 4"), ("x-ai/grok-4:free", "xAI: Grok 4 (free)"),
                                      ("x-ai/grok-5-mini:free", "xAI: Grok 5 Mini (free)"), ("x-ai/grok-4-mini", "xAI: Grok 4 Mini")])
        #expect(folder.main.map(\.name) == ["Grok 5", "Grok 5 Free", "Grok 5 Mini Free"])
        #expect(Self.names(folder, .previous) == ["Grok 4", "Grok 4 Free", "Grok 4 Mini"])
    }

    /// Between equal versions the date in the list decides, not the order
    @Test func equalVersions() throws {
        let folder = try Self.folder([("x-ai/grok-5-a", "xAI: Grok 5 0301"), ("x-ai/grok-5-b", "xAI: Grok 5 0601"), ("x-ai/grok-5-c", "xAI: Grok 5 Exp"), ("x-ai/grok-4.9", "xAI: Grok 4.9"), ("x-ai/grok-4.8", "xAI: Grok 4.8"),
                                      ("x-ai/grok-4.7", "xAI: Grok 4.7")], created: [3, 6, 2, 9, 8, 7])
        #expect(folder.main.map(\.name) == ["Grok 5 0601"])
    }

    /// Only some companies keep the lines they have not renewed
    @Test func olderGenerations() throws {
        func models(_ key: String, _ name: String) -> [(String, String)] { [("6", "6"), ("6-pro", "6.1 Pro"), ("5-mini", "5.5 Mini"), ("5", "5"), ("4", "4"), ("4-mini", "4 Mini")].map { ("\(key)/\($0.0)x", "Lab: \(name) \($0.1)") } }
        #expect(try Self.folder(models("openai", "GPT")).main.map(\.name) == ["GPT 6", "GPT 6.1 Pro"])
        #expect(try Self.folder(models("anthropic", "Claude")).main.map(\.name) == ["Claude 6", "Claude 6.1 Pro", "Claude 5.5 Mini"])
    }

    /// 4o, 5V and the like are beside the numbers: an older one is never new, and a newer one is a line of its own
    @Test func versionsWithALetter() throws {
        let rest = [("openai/gpt-6", "OpenAI: GPT-6"), ("openai/gpt-5", "OpenAI: GPT-5"), ("openai/gpt-5-mini", "OpenAI: GPT-5 Mini"), ("openai/gpt-4", "OpenAI: GPT-4"), ("openai/gpt-3", "OpenAI: GPT-3")]
        #expect(Self.names(try Self.folder([("openai/gpt-4o", "OpenAI: GPT-4o")] + rest), .previous).contains("GPT 4o"))
        #expect(try Self.folder([("openai/gpt-7o", "OpenAI: GPT-7o")] + rest).main.map(\.name) == ["GPT 7o"])
    }

    /// Nothing is folded when nothing would be left open
    @Test func neverOnlyGroups() throws {
        let folder = try Self.folder((1...7).map { ("google/gemma-\($0)", "Google: Gemma \($0)") })
        #expect(folder.groups.isEmpty && folder.main.count == 7)
        #expect(try Self.folder([("google/gemini-decision-4", "Google: Gemini 4 Decision"), ("google/gemini-4", "Google: Gemini 4")] + (1...5).map { ("google/gemini-3.\($0)", "Google: Gemini 3.\($0)") }).groups.map(\.kind) == [.previous, .other])
    }

    /// Sound and video as well, which the app cannot show, but never a model that makes no text
    @Test func whatIsMade() throws {
        let list = try Self.list(["google/a-1|Google: A 1|1|text+audio|0|0", "google/b-1|Google: B 1|1|video+text|0|0", "google/c-1|Google: C 1|1|image+text|0|0", "google/d-1|Google: D 1|1|text|0|0", "google/e-1|Google: E 1|1|audio|0|0"])
        #expect(list.models.map(\.makesMedia) == [true, true, true, false])
        #expect(list.models.map(\.created) == [1, 1, 1, 1])
    }
}
