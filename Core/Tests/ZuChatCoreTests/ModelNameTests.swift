import Foundation
import Testing
@testable import ZuChatCore

struct ModelNameTests {
    @Test(arguments: [
        ("google/gemini-5.3-flash-lite", "Gemini 5.3 (Flash Lite)"), ("google/gemini-5.3-flash", "Gemini 5.3 (Flash)"),
        ("openai/gpt-4o-mini-2024-07-18", "GPT 4o (Mini 18 Jul 2024)"), ("openai/gpt-oss-120b", "GPT OSS (120B)"), ("openai/o3-mini", "o3 (Mini)"),
        ("meta-llama/llama-3.3-70b-instruct", "Llama 3.3 (70B Instruct)"), ("qwen/qwen3.5-plus-20260420", "Qwen 3.5 (Plus 20 Apr 2026)"),
        ("qwen/qwen3-235b-a22b", "Qwen 3 (235B A22B)"), ("mistralai/mistral-medium-3-5", "Mistral Medium 3.5"), ("deepseek/deepseek-r1-0528", "DeepSeek R1 (0528)"),
        ("cohere/command-r-08-2024", "Command R (Aug 2024)"), ("nvidia/nemotron-3-ultra-550b-a55b:free", "Nemotron 3 (Ultra 550B A55B, Free)"),
        ("~anthropic/claude-opus-latest", "Claude Opus (Latest)"), ("moonshotai/kimi-k2-thinking", "Kimi K2 (Thinking)"),
    ])
    func ids(_ slug: String, _ title: String) { #expect(ModelName(slug: slug, name: slug)?.title == title) }

    /// OpenRouter's own names know more than the ids
    @Test(arguments: [
        ("google/gemini-5.3-flash-lite", "Google: Gemini 5.3 Flash Lite", "Gemini 5.3 (Flash Lite)"), ("openai/gpt-5.2-pro", "OpenAI: GPT-5.2 Pro", "GPT 5.2 (Pro)"),
        ("openai/gpt-4o-2024-05-13", "OpenAI: GPT-4o (2024-05-13)", "GPT 4o (13 May 2024)"), ("mistralai/mistral-small-2603", "Mistral: Mistral Small 4", "Mistral Small 4"),
        ("mistralai/mistral-large-2512", "Mistral: Mistral Large 3 2512", "Mistral Large 3 (2512)"), ("qwen/qwen3-coder:free", "Qwen: Qwen3 Coder (free)", "Qwen 3 (Coder, Free)"),
        ("qwen/qwen-2.5-72b-instruct", "Qwen2.5 72B Instruct", "Qwen 2.5 (72B Instruct)"), ("openrouter/auto", "Auto Router", "Auto Router"), ("openai/gpt-5", "My favourite", "My favourite"),
    ])
    func names(_ slug: String, _ name: String, _ title: String) { #expect(ModelName(slug: slug, name: name)?.title == title) }

    @Test func foldersAndOthers() {
        let models = [("newlab/abc-2", "NewLab: ABC 2"), ("newlab/abc-1", "newlab/abc-1"), ("meta-llama/llama-4-scout", ""), ("meta/muse-1", "Meta: Muse 1"), ("home-model", "home-model"), ("a/", "")]
            .map { Model(slug: $0.0, name: $0.1) }
        let (folders, others) = ModelFolder.sort(models)
        #expect(folders.map(\.name) == ["Meta", "NewLab"])
        #expect(folders.map { $0.items.map(\.title) } == [["Llama 4 (Scout)", "Muse 1"], ["ABC 2", "Abc 1"]])
        #expect(others.map(\.title) == ["home-model", "a/"])
        #expect(folders[0].matching("meta scout").count == 1)
    }

    /// OpenRouter gives one company two names
    @Test func aCompanyIsThereOnce() {
        let folders = ModelFolder.sort([Model(slug: "bytedance/ui-tars-1.5-7b", name: "ByteDance: UI-TARS 7B"), Model(slug: "bytedance-seed/seed-2.0-mini", name: "ByteDance Seed: Seed 2.0 Mini")]).folders
        #expect(folders.map(\.name) == ["ByteDance"])
        #expect(folders.first?.items.map(\.full) == ["ByteDance UI TARS 7B", "ByteDance Seed 2.0 Mini"])
    }

    /// Two models never look the same
    @Test func doubles() {
        let folder = ModelFolder.sort([Model(slug: "lab/one-1", name: "Lab: One 1"), Model(slug: "lab/one-1.0", name: "Lab: One 1")]).folders[0]
        #expect(folder.items.map(\.title) == ["Lab: One 1", "Lab: One 1"])
        #expect(folder.items.map(\.name) == ["Lab: One 1", "Lab: One 1"] && folder.items.map(\.full) == folder.items.map(\.name))
    }

    /// The best known companies come first, whatever OpenRouter calls them, and then the alphabet
    @Test func order() {
        let models = [("zeta/z-1", "Zeta: Z 1"), ("meta-llama/llama-4", "Meta: Llama 4"), ("x-ai/grok-4.6", "SpaceXSI: Grok 4.6"), ("alpha/a-1", "Alpha: A 1"), ("google/gemini-5", "Google: Gemini 5"),
                      ("anthropic/claude-6", "Anthropic: Claude 6"), ("meta/muse-1", "Meta: Muse 1"), ("openai/gpt-5", "OpenAI: GPT-5"), ("beta/b-1", "Beta: B 1")].map { Model(slug: $0.0, name: $0.1) }
        let folders = ModelFolder.sort(models).folders
        #expect(folders.map(\.name) == ["Anthropic", "OpenAI", "Google", "xAI", "Meta", "Alpha", "Beta", "Zeta"])
        #expect(folders[4].items.count == 2)
        // Found by the raw name and the id as well, and by both names of the company
        #expect(folders[3].matching("spacexsi").count == 1 && folders[3].matching("x-ai/grok").count == 1)
        #expect(folders[0].matching("anthropic").count == 1 && folders[0].matching("anthropic claude 6").count == 1 && folders[0].matching("openai").isEmpty)
    }

    /// The eight that are always there, whatever order they come in
    @Test func theFirstEight() {
        let keys = ["cohere", "meta", "x-ai", "mistralai", "qwen", "moonshotai", "deepseek", "google", "openai", "anthropic"]
        let names = ModelFolder.sort(keys.map { Model(slug: "\($0)/thing-1") }).folders.map(\.name)
        #expect(names == ["Anthropic", "OpenAI", "Google", "DeepSeek", "Qwen", "Mistral", "xAI", "Meta", "Cohere", "Moonshot AI"])
    }

    /// Every row has the whole name, without brackets. Where companies are mixed, it says whose a model is when the name does not.
    @Test(arguments: [
        ("anthropic/claude-opus-5", "Anthropic: Claude Opus 5", "Claude Opus 5", "Claude Opus 5"), ("google/gemini-4-argon", "Google: Gemini 4 Argon", "Gemini 4 Argon", "Gemini 4 Argon"),
        ("google/gemma-4-31b-it", "Google: Gemma 4 31B", "Gemma 4 31B", "Google Gemma 4 31B"), ("openai/gpt-5-mini", "OpenAI: GPT-5 Mini", "GPT 5 Mini", "OpenAI GPT 5 Mini"),
        ("x-ai/grok-4", "SpaceXSI: Grok 4", "Grok 4", "Grok 4"), ("mistralai/mistral-large", "Mistral: Mistral Large", "Mistral Large", "Mistral Large"),
        ("minimax/minimax-m2", "MiniMax: MiniMax M2", "MiniMax M2", "MiniMax M2"), ("qwen/qwen3-coder:free", "Qwen: Qwen3 Coder (free)", "Qwen 3 Coder Free", "Qwen 3 Coder Free"),
        ("meta-llama/llama-4-scout", "Meta: Llama 4 Scout", "Llama 4 Scout", "Meta Llama 4 Scout"), ("cohere/command-a", "Cohere: Command A", "Command A", "Cohere Command A"),
        ("openai/gpt-4o-2024-11-20", "OpenAI: GPT-4o (2024-11-20)", "GPT 4o 20 Nov 2024", "OpenAI GPT 4o 20 Nov 2024"), ("moonshotai/kimi-k3", "MoonshotAI: Kimi K3", "Kimi K3", "Kimi K3"),
        // A second name for the same model would only make it longer
        ("google/gemini-3.1-flash-image", "Google: Nano Banana 2 (Gemini 3.1 Flash Image)", "Nano Banana 2", "Google Nano Banana 2"),
        // Only whole words, and something has to be left
        ("mistralai/mistralish-1", "Mistral: Mistralish 1", "Mistralish 1", "Mistral Mistralish 1"), ("sakana/sakana", "Sakana: Sakana", "Sakana", "Sakana"),
    ])
    func namesInTheSheet(_ slug: String, _ name: String, _ row: String, _ full: String) throws {
        let item = try #require(ModelFolder.sort([Model(slug: slug, name: name)]).folders.first?.items.first)
        #expect(item.name == row && item.full == full)
    }

    /// A company has its own name, and its icon may be that of its models
    @Test func companyNames() {
        let models = [("google/gemini-5", "Google: Gemini 5"), ("anthropic/claude-6", "Anthropic: Claude 6"), ("x-ai/grok-5", "SpaceXSI: Grok 5"), ("moonshotai/kimi-k3", "MoonshotAI: Kimi K3"), ("openai/gpt-6", "OpenAI: GPT-6")]
        let folders = ModelFolder.sort(models.map { Model(slug: $0.0, name: $0.1) }).folders
        #expect(folders.map(\.name) == ["Anthropic", "OpenAI", "Google", "xAI", "Moonshot AI"])
        #expect(folders.map(\.familiar) == ["Claude", "OpenAI", "Gemini", "Grok", "Kimi"])
        // Found under all its names
        #expect(folders[4].matching("moonshotai").count == 1 && folders[4].matching("moonshot kimi").count == 1)
    }

    /// Favourites have the same names as in the list, also with an ending that only chooses a server
    @Test func itemsOfAList() throws {
        let list = ModelList([Model(slug: "google/gemini-2.5-pro", name: "Google: Gemini 2.5 Pro"), Model(slug: "lab/one-1", name: "Lab: One 1"), Model(slug: "lab/one-1.0", name: "Lab: One 1"), Model(slug: "home")], checked: .now)
        #expect(list.item(try #require(list.model("google/gemini-2.5-pro"))).full == "Gemini 2.5 Pro")
        #expect(list.item(try #require(list.model("google/gemini-2.5-pro:nitro"))).full == "Gemini 2.5 Pro Nitro")
        #expect(list.item(Model(slug: "lab/one-1")).full == "Lab: One 1" && list.item(Model(slug: "home")).full == "home")
        #expect(list.folder(of: Model(slug: "google/gemini-2.5-pro:nitro"))?.name == "Google" && list.folder(of: Model(slug: "home"))?.name == "Other")
        #expect(list.folder(of: Model(slug: "nobody/x-1")) == nil)
        // Those whose names say no company come at the end
        #expect(list.companies.map(\.name) == ["Google", "Lab", "Other"] && list.companies.last?.isOther == true)
        #expect(ModelList([Model(slug: "lab/one-1")], checked: .now).companies.count == 1)
    }

    /// Every word, in the names and in the company; in the order of the companies
    @Test func results() {
        let list = ModelList([("minimax/minimax-m2", "MiniMax: MiniMax M2"), ("google/gemini-2.5-pro", "Google: Gemini 2.5 Pro"), ("openai/gpt-5-mini", "OpenAI: GPT-5 Mini"), ("openai/gpt-5", "OpenAI: GPT-5"), ("mini", "")].map { Model(slug: $0.0, name: $0.1) }, checked: .now)
        #expect(list.matching("mini").map(\.full) == ["OpenAI GPT 5 Mini", "Gemini 2.5 Pro", "MiniMax M2", "mini"])
        #expect(list.matching(" openai  MINI ").map(\.full) == ["OpenAI GPT 5 Mini"])
        #expect(list.matching("nothing").isEmpty)
    }

    @Test func friendlyNames() {
        #expect(Model(slug: "openai/gpt-5.2-pro", name: "OpenAI: GPT-5.2 Pro").title == "GPT 5.2 (Pro)")
        #expect(Model(slug: "openai/gpt-5.2-pro").title == "GPT 5.2 (Pro)")
        #expect(ModelName.title(slug: "openai/gpt-5.2", name: "OpenAI: GPT-5.2") == "GPT 5.2")
        #expect(ModelName.title(slug: "openai/gpt-5.2") == "GPT 5.2")
        #expect(ModelName.title(slug: nil, name: "OpenAI: GPT-5.2") == "GPT 5.2")
        // Other services had ids without a company
        #expect(ModelName.title(slug: "gpt-4o-mini", name: "gpt-4o-mini") == "GPT 4o (Mini)")
        #expect(ModelName.title(slug: nil) == nil && ModelName.title(slug: "") == nil)
    }

    /// The interface only shows `title`. This goes through its source, so that raw names do not creep back.
    @Test func viewsShowFriendlyNames() throws {
        let app = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../ZuChat").standardizedFileURL
        let files = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" && $0.lastPathComponent != "Demo.swift" }
        #expect(files.count > 30)
        for file in files {
            for (number, line) in try String(contentsOf: file, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !line.contains("ModelName.title(") {
                #expect(line.firstMatch(of: /[mM]odel\??\.name\b|\bmodelName\b/) == nil, "\(file.lastPathComponent):\(number + 1) shows the raw name of a model")
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MODELS"] != nil)) func live() throws {
        let data = try Data(contentsOf: URL(filePath: ProcessInfo.processInfo.environment["MODELS"]!))
        let start = ContinuousClock.now
        for _ in 0..<10 { _ = try ModelList(data, checked: .now) }
        let list = try ModelList(data, checked: .now), (folders, others) = (list.folders, list.others)
        print("LIVE \(list.models.count) models read in \((ContinuousClock.now - start) / 11)")
        let lines = folders.flatMap { f in ([("Main", f.main)] + f.groups.map { ($0.kind.rawValue, $0.items) }).flatMap { place, items in items.map { "\(f.name)\t\(place)\t\($0.name)\t\($0.model.name)" } } } + others.map { "OTHER \($0.title)" }
        try lines.joined(separator: "\n").write(toFile: ProcessInfo.processInfo.environment["MODELS"]! + ".txt", atomically: true, encoding: .utf8)
    }
}
