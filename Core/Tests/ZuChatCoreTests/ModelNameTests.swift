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
        #expect(ModelFolder.matching("meta scout", folders[0].items, in: "Meta").count == 1)
    }

    /// Two models never look the same
    @Test func doubles() {
        let folder = ModelFolder.sort([Model(slug: "lab/one-1", name: "Lab: One 1"), Model(slug: "lab/one-1.0", name: "Lab: One 1")]).folders[0]
        #expect(folder.items.map(\.title) == ["Lab: One 1", "Lab: One 1"])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MODELS"] != nil)) func live() throws {
        let json = try JSON(parsing: Data(contentsOf: URL(filePath: ProcessInfo.processInfo.environment["MODELS"]!)))
        let models = (json["data"].array ?? []).map { Model(slug: $0["id"].string ?? "", name: $0["name"].string) }
        let (folders, others) = ModelFolder.sort(models)
        let lines = folders.flatMap { f in f.items.map { "\($0.model.slug)\t\(f.name)\t\($0.title)\t\($0.model.name)" } } + others.map { "OTHER \($0.title)" }
        let start = ContinuousClock.now
        for _ in 0..<10 { _ = ModelFolder.sort(models) }
        print("LIVE Test run with \(models.count) models: \((ContinuousClock.now - start) / 10)")
        try lines.joined(separator: "\n").write(toFile: ProcessInfo.processInfo.environment["MODELS"]! + ".txt", atomically: true, encoding: .utf8)
    }
}
