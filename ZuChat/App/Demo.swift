#if DEBUG
import SwiftUI
import Synchronization
import ZuChatCore

/// Made-up data and a pretend provider for the tests on the simulator. Not part of the released app.
enum Demo {
    /// The app itself follows iOS
    static var scheme: ColorScheme? { CommandLine.arguments.contains("--dark") ? .dark : CommandLine.arguments.contains("--light") ? .light : nil }

    static func start() throws -> AppModel? {
        let arguments = CommandLine.arguments
        guard arguments.contains("--demo") else { return nil }
        // The tests look for things from inside the app, and note every step in its error output. When that is read too slowly,
        // the note waits, and the main thread with it: some tests stood still for minutes.
        freopen("/dev/null", "w", stderr)
        let folder = FileManager.default.temporaryDirectory.appending(path: "demo")
        if !arguments.contains("--keep") { try? FileManager.default.removeItem(at: folder) }
        let store = try Store(folder)
        if try store.count("ConversationEntity") == 0, !arguments.contains("--fresh") {
            UserDefaults.standard.set(41, forKey: "launches")
            try fill(store)
            // As if it had been loaded a while ago
            try DemoTransport.list.write(to: folder.appending(path: "models.json"))
        }
        let engine = try Engine(store: store, device: .phone, transport: DemoTransport())
        // For each chat of an assistant that is deleted, as if it had very many
        if arguments.contains("--slow-deletes") { engine.beforeDeleting = { try await Task.sleep(for: .seconds(1)) } }
        let app = AppModel(engine)
        setPhase = { [weak app] in app?.phase = $0 }
        if arguments.contains("--backup") { Task { await tryBackups(app.engine) } }
        return app
    }

    /// What Face ID says, a moment later. Without a face until a test gives it one.
    static func face() async -> Bool? {
        guard CommandLine.arguments.contains("--demo") else { return nil }
        // As on an iPhone: Face ID takes the app aside, and its answer comes a moment before the app is back
        let isAside = CommandLine.arguments.contains("--aside")
        if isAside { setPhase(.inactive) }
        defer {
            if isAside {
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    setPhase(.active)
                }
            }
        }
        // The slow one gives the tests time to look at the padlock
        try? await Task.sleep(for: .milliseconds(CommandLine.arguments.contains("--slow-face") ? 4000 : CommandLine.arguments.contains("--slowest-face") ? 10_000 : 300))
        guard CommandLine.arguments.contains("--faceless") else { return true }
        return ProcessInfo.processInfo.environment["ZUCHAT_OUT"].map { FileManager.default.fileExists(atPath: $0 + "/face.txt") } ?? false
    }

    /// How often each clock asks to be called, and 0 when it stops. The tests see whether the screen could slow down.
    static func rate(_ name: String, _ rate: Int) {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"], name != "camera" else { return }
        rates.append("\(Int(CACurrentMediaTime() * 1000)) \(name) \(rate)")
        try? rates.joined(separator: "\n").write(toFile: folder + "/rates.txt", atomically: true, encoding: .utf8)
    }
    private static var rates: [String] = []

    private static var setPhase: (ScenePhase) -> Void = { _ in }

    /// What happened around a locked assistant, in order
    static func step(_ text: String, in file: String = "lock.txt") {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        let path = folder + "/" + file, old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        try? (old + text + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// For the tests, which cannot see it
    static func note(_ file: String, _ text: String) {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        try? text.write(toFile: folder + "/" + file, atomically: true, encoding: .utf8)
    }

    /// Restores a backup made here and one of the Android app, and writes down what came back
    private static func tryBackups(_ engine: Engine) async {
        let environment = ProcessInfo.processInfo.environment
        guard let out = environment["ZUCHAT_OUT"], let android = environment["ZUCHAT_ANDROID"] else { return }
        var lines: [String] = []
        do {
            let own = try engine.store.createBackup(.init(), settings: engine.settings, launches: 3)
            let chats = try engine.store.count("ConversationEntity")
            let first = try await engine.restore(own, .init())
            lines.append("own \(first.chats == chats && chats > 1 && first.messages > 0 && !engine.chats.isEmpty)")
        } catch { lines.append("own \(error.localizedDescription)") }
        do {
            let url = FileManager.default.temporaryDirectory.appending(path: "android.zip")
            let zip = try ZipWriter(url)
            try zip.add("settings.json", engine.settings.raw.data)
            try zip.add("rikka_hub.db", Data(contentsOf: URL(filePath: android)))
            try zip.finish()
            let result = try await engine.restore(url, .init())
            lines.append("android \(result.chats == 1 && result.messages == 2 && engine.chats.first?.title == "Trip")")
        } catch { lines.append("android \(error.localizedDescription)") }
        try? lines.joined(separator: "\n").write(toFile: out + "/backup.txt", atomically: true, encoding: .utf8)
    }

    private static func fill(_ store: Store) throws {
        var settings = try store.loadSettings()
        if CommandLine.arguments.contains("--pin") { settings.display.scrollMode = .pin }
        if CommandLine.arguments.contains("--grey") { settings.display.greyDark = true }
        if CommandLine.arguments.contains("--sms") { settings.display.greenBubbles = true }
        settings.display.nickname = "Sam"
        settings.backupReminder.enabled = true
        settings.apiKey = "demo-key"
        let models = DemoTransport.models.prefix(4).map { Model(slug: $0.slug, name: $0.name) }, model = models[0]
        settings.chatModelID = model.id
        settings.fastModelID = model.id
        settings.favourites = [models[2].id]
        let tags = [Tag(name: "Work"), Tag(name: "Home")]
        settings.tags = tags
        var cook = Assistant(name: "Cook")
        cook.avatar = .emoji("🍳")
        cook.systemPrompt = "You help with recipes. Use metric units and UK ingredients."
        // 3,000 words in paragraphs of different lengths
        if CommandLine.arguments.contains("--long-prompt") {
            let sentence = "Say what to buy, how long it takes and what can be made the day before. "
            for i in 1...60 { cook.systemPrompt += "\n\nRule \(i). " + String(repeating: sentence, count: 1 + i % 5) }
            cook.systemPrompt += "\n\nThe last line."
        }
        cook.tags = [tags[1].id]
        cook.memory = true
        settings.assistants.append(cook)
        var diary = Assistant(name: "Diary")
        if CommandLine.arguments.contains("--private") {
            diary.avatar = .emoji("📔")
            diary.systemPrompt = "You keep my secrets."
            diary.isPrivate = true
            if CommandLine.arguments.contains("--fading") { diary.chatLife = .day }
            settings.assistants.append(diary)
        }
        if CommandLine.arguments.contains("--all-private") { for i in settings.assistants.indices { settings.assistants[i].isPrivate = true } }
        // More than fit on a screen
        if CommandLine.arguments.contains("--crowd") { settings.assistants += (1...20).map { Assistant(name: "Helper \($0)") } }
        var main = settings.assistants[0]
        main.memory = true
        main.localTools = [.time, .chart, .askUser, .javascript]
        if CommandLine.arguments.contains("--lists") {
            main.setup.role = "A friend who knows films"
            main.setup.tracked = "Films to watch:\nDune\nAlien\n\nWatched:\nHeat"
        }
        settings.update(main)
        try store.save(settings)

        func reply(_ parts: [Part], usage: Usage = Usage(prompt: 1840, completion: 412, cached: 1200)) -> Message {
            var message = Message(role: .assistant, parts: parts, createdAt: .now.addingTimeInterval(-40), modelID: model.id)
            message.modelSlug = model.slug
            message.modelName = model.name
            message.finishedAt = .now.addingTimeInterval(-30)
            message.usage = usage
            message.lastUsage = usage
            return message
        }
        func save(_ title: String, _ nodes: [Node], days: Double, folder: ID? = nil, pinned: Bool = false, assistant: ID? = nil) throws {
            var chat = Chat(assistantID: assistant ?? main.id, title: title, nodes: nodes, folderID: folder)
            chat.isPinned = pinned
            chat.createdAt = .now.addingTimeInterval(-days * 86400)
            chat.updatedAt = chat.createdAt
            chat.config = ChatConfig()
            chat.config?.modelID = model.id
            chat.config?.reasoning = .medium
            try store.save(chat)
        }

        let trips = try store.addFolder("Trips", to: main.id)
        try save("Weekend in Bath", [Node(.user("Plan a weekend in Bath")), Node(reply([.text("Day one: the Roman Baths, then the Royal Crescent.")]))], days: 3, folder: trips.id)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600)).jpegData(withCompressionQuality: 0.8) { context in
            for (index, color) in [UIColor.systemTeal, .systemIndigo, .systemOrange].enumerated() {
                color.setFill()
                context.fill(CGRect(x: 0, y: index * 200, width: 900, height: 200))
            }
        }
        let photo = try store.files.save(picture, extension: "jpg")
        let notes = try store.files.save(Data("Some notes".utf8), extension: "txt")
        try save("Photo of a flag", [
            Node(Message(role: .user, parts: [.text("What is this?"), .image(photo), Part(.document(url: notes, name: "notes.txt", mime: "text/plain"))])),
            Node(reply([.text("Three horizontal bands: teal, indigo and orange.")])),
        ], days: 0.2)

        // To see what the length of a chat costs while the sidebar opens
        if CommandLine.arguments.contains("--frames") {
            func long(_ parts: Int) -> Message { reply([.text((1...parts).map { DemoTransport.long.replacing("#PART", with: "Part \($0)") }.joined(separator: "\n\n"))]) }
            try save("One long reply", [Node(.user("Bread"))] + [Node(long(16))], days: 0.01)
            try save("Three long replies", (0..<3).flatMap { _ in [Node(.user("Bread")), Node(long(16))] }, days: 0.02)
            try save("Many short messages", (0..<60).flatMap { [Node(.user("Question \($0)")), Node(reply([.text("A short answer.")]))] }, days: 0.03)
        }

        if CommandLine.arguments.contains("--links") {
            var sourced = reply([.text("The words on [this page](https://example.com/bread) say it best, and there is [a letter](mailto:someone@example.com) as well.")])
            sourced.citations = [Citation(title: "Bread", url: "https://example.com/bread"), Citation(title: "Flour", url: "https://example.com/flour")]
            try save("A reply with sources", [Node(.user("Where is this from?")), Node(sourced)], days: 0.01)
        }

        let thinking = Part(.reasoning(Reasoning("**Checking the formula**\nThe quadratic formula covers both roots.", createdAt: .now.addingTimeInterval(-9), finishedAt: .now.addingTimeInterval(-4.6))))
        var time = ToolCall(id: "a", name: "get_time_info", input: "{}", output: [.text(#"{"time":"10:30"}"#)])
        time.startedAt = .now.addingTimeInterval(-4)
        time.finishedAt = .now.addingTimeInterval(-3.7)
        let versions = Node(messages: [reply([.text("A shorter first answer.")]), reply([thinking, Part(.tool(time)), .text(markdown)])], selected: 1)
        try save("Everything Markdown can do", [Node(.user("Show me *everything* you can format")), versions], days: 0.1, pinned: true)

        let chart = ToolCall(id: "b", name: LocalTools.chart, input: #"{"style":"bar","title":"Rainfall in mm","x_axis":{"data":["Jan","Feb","Mar","Apr","May"]},"y_axis":{"title":"mm"},"series":[{"name":"Leeds","values":[72,55,58,60,54]},{"name":"London","values":[55,41,42,44,49]}]}"#, output: [.text("ok")])
        try save("Rainfall chart", [Node(.user("Chart the rainfall in Leeds and London")), Node(reply([Part(.tool(chart)), .text("Leeds is wetter in every month.")]))], days: 1)
        let asks = ToolCall(id: "c", name: LocalTools.askUser, input: #"{"questions":[{"id":"q1","question":"Which budget do you have in mind?","options":["Under £500","£500 to £1,000","More"],"selection_type":"single"}]}"#, approval: .pending)
        try save("Choosing a laptop", [Node(.user("Help me choose a laptop")), Node(reply([Part(.tool(asks))]))], days: 1.1)
        if CommandLine.arguments.contains("--lists") {
            let offer = ToolCall(id: "e", name: Proposal.toolName, input: #"{"question":"Have you watched this?","action":"move","line":"Dune","below":"Watched:"}"#, approval: .pending)
            try save("Film night", [Node(.user("Dune was great")), Node(reply([.text("The sound design alone is worth seeing it for."), Part(.tool(offer))]))], days: 0.01)
        }
        let many = ToolCall(id: "d", name: LocalTools.askUser, input: #"{"questions":[{"id":"q1","question":"Where to?","options":["The coast","The mountains"],"selection_type":"single"},{"id":"q2","question":"What do you like?","options":["Walking","Museums","Good food"],"selection_type":"multi"},{"id":"q3","question":"Is a car all right?","options":["Yes","No"],"selection_type":"single","allow_other":false},{"id":"q4","question":"Anything else?"}]}"#, approval: .pending)
        try save("Planning a holiday", [Node(.user("Plan a holiday for me")), Node(reply([Part(.tool(many))]))], days: 1.2)
        try save("Pancakes for four", [Node(.user("Pancakes for four people")), Node(reply([.text("200 g plain flour, 4 eggs, 500 ml milk and a pinch of salt.")]))], days: 0.5, assistant: cook.id)
        if CommandLine.arguments.contains("--private") {
            try save("Hidden rainfall", [Node(.user("A secret about rainfall")), Node(reply([.text("Nobody will hear of it.")]))], days: 0.5, assistant: diary.id)
            try save("Long ago", [Node(.user("An old secret")), Node(reply([.text("Nor of this.")]))], days: 3, assistant: diary.id)
        }
        for (index, title) in ["Fixing a dripping tap", "Notes on Rust lifetimes", "Birthday ideas", "Reading list", "Explain compound interest", "Email to the landlord", "Bike or bus", "Sourdough starter", "What is a monad", "Gift for a runner", "Packing list", "Shelf with a French cleat", "Learning chess openings", "Names for a cat", "Train to Inverness", "Better sleep", "Sorting old photos", "Two-stroke engines"].enumerated() {
            try save(title, [Node(.user(title)), Node(reply([.text("Here is a made-up reply about this.")]))], days: Double(index * 3 + 2))
        }

        for day in 0..<200 where day % 7 != 3 {
            for request in 0...(day * 7 % 5) {
                let other = models[(day + request) % 4]
                try store.record(
                    Usage(prompt: 900 + day * 37 % 2400, completion: 150 + request * 210, cached: day * 13 % 800), for: request == 3 ? .title : .chat,
                    at: .now.addingTimeInterval(-Double(day) * 86400), modelID: other.id, modelName: other.name, assistantID: main.id
                )
            }
        }
        for (path, title, summary, body) in [
            ("/profile.md", "Profile", "Who Sam is", "- [stated] Lives in Leeds\n- Works as a teacher"),
            ("/topics/cooking.md", "Cooking", "What Sam cooks", "- Vegetarian on weekdays"),
            ("/people/alex.md", "Alex", "Sam's friend", "- [stated] Plays the cello"),
        ] {
            try store.writeMemory(main.id, path, MemoryFile(path: path, content: "").editing(title: title, description: summary, aliases: [], body: body))
        }
    }

    private static let markdown = #"""
        ## Heading

        Some **bold**, *italic*, ~~struck~~ and `code`, a [link](https://example.com) and a colour `#FF8800`.

        1. First step
        2. Second step
           - A nested point
        - [x] Done
        - [ ] Not done

        > A quote over
        > two lines

        Inline maths such as $x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$ sits in the text.

        $$\int_0^\infty e^{-x^2}\,dx = \frac{\sqrt{\pi}}{2}$$

        | City | People | Area |
        |:-----|-------:|:----:|
        | Leeds | 812,000 | 552 km² |
        | York | 202,800 | 272 km² |

        ```swift
        func greet(_ name: String) -> String {
            // Says hello
            return "Hello, \(name)!"
        }
        ```

        ```mermaid
        graph LR
            A[Question] --> B{Clear?}
            B -->|Yes| C[Answer]
            B -->|No| D[Ask again]
            D --> A
        ```
        """#
}

/// What was asked to go wrong the first time only
nonisolated private let failedOnce = Mutex(false)

/// Replies word by word, a bit like OpenRouter
private struct DemoTransport: Transport {
    static let models: [(slug: String, name: String)] = [
        ("anthropic/claude-sonnet", "Anthropic: Claude Sonnet"), ("openai/gpt-5", "OpenAI: GPT-5"), ("google/gemini-pro", "Google: Gemini Pro"), ("deepseek/deepseek-chat", "DeepSeek: DeepSeek Chat"),
        ("anthropic/claude-haiku", "Anthropic: Claude Haiku"), ("openai/gpt-5-mini", "OpenAI: GPT-5 Mini"), ("x-ai/grok-4", "SpaceXSI: Grok 4"), ("meta-llama/llama-4-maverick", "Meta: Llama 4 Maverick"),
        ("mistralai/mistral-large", "Mistral: Mistral Large"), ("qwen/qwen-max", "Qwen: Qwen Max"), ("cohere/command-a", "Cohere: Command A"),
    ]

    /// Enough companies to scroll through, prices of every kind, and a model that says no company
    private static let more: [(slug: String, name: String, price: (String, String))] = known.map { ($0.0, $0.1, ("0.0000005", "0.000002")) } + [
        ("anthropic/claude-nine", "Anthropic: Claude Nine", ("0.0000001", "0.0000004")), ("anthropic/claude-ten", "Anthropic: Claude Ten", ("0.00003", "0.00015")),
        ("anthropic/claude-eleven", "Anthropic: Claude Eleven", ("0", "0")), ("anthropic/claude-twelve", "Anthropic: Claude Twelve", ("-1", "-1")), ("home-model", "home-model", ("0.000001", "0.000002")),
    ]

    private static let known: [(String, String)] = [
        ("perplexity/sonar", "Perplexity: Sonar"), ("nvidia/nemotron-3", "NVIDIA: Nemotron 3"), ("moonshotai/kimi-k3", "MoonshotAI: Kimi K3"), ("z-ai/glm-5", "Z.ai: GLM 5"), ("minimax/minimax-m2", "MiniMax: MiniMax M2"),
        ("bytedance/seed-2", "ByteDance: Seed 2"), ("xiaomi/mimo-v2", "Xiaomi: MiMo V2"), ("stepfun/step-3", "StepFun: Step 3"), ("tencent/hunyuan-4", "Tencent: Hunyuan 4"), ("thinkingmachines/inkling", "Thinking Machines: Inkling"),
        ("sensenova/sensenova-6", "SenseNova: SenseNova 6"), ("amazon/nova-2", "Amazon: Nova 2"), ("ibm-granite/granite-4", "IBM: Granite 4"), ("meituan/longcat-1", "Meituan: LongCat 1"), ("inference-net/schematron", "Inference.net: Schematron"),
        ("liquid/lfm-3", "LiquidAI: LFM 3"), ("upstage/solar-pro-4", "Upstage: Solar Pro 4"), ("writer/palmyra-x5", "Writer: Palmyra X5"), ("rekaai/reka-flash-3", "Reka AI: Reka Flash 3"), ("sakana/fugu", "Sakana: Fugu"),
    ]

    /// A company whose models are in groups, and one that has a single name for all of them: with "--groups"
    private static let grouped: [(slug: String, name: String, price: (String, String), makes: String)] = [
        ("gemini-4-argon", "Gemini 4 Argon", ("0.000004", "0.00002"), "text"), ("gemini-4-neon", "Gemini 4 Neon", ("0.000002", "0.00001"), "text"), ("gemini-3.8-flash", "Gemini 3.8 Flash", ("0.0000005", "0.000003"), "text"),
        ("gemini-3.1-pro-preview-customtools", "Gemini 3.1 Pro Preview Custom Tools", ("0.000002", "0.000012"), "text"), ("gemini-3.1-pro-preview", "Gemini 3.1 Pro Preview", ("0.000002", "0.000012"), "text"),
        ("gemini-3.5-flash-lite", "Gemini 3.5 Flash Lite", ("0.0000001", "0.0000004"), "text"), ("gemini-3.7-flash", "Gemini 3.7 Flash", ("0.0000005", "0.000003"), "text"), ("gemini-3-argon", "Gemini 3 Argon", ("0.000003", "0.00002"), "text"),
        ("gemini-2.5-flash", "Gemini 2.5 Flash", ("0.0000003", "0.000002"), "text"), ("lyria-4", "Lyria 4", ("0.000001", "0.000001"), #"text","audio"#), ("nano-banana-2", "Nano Banana 2 (Gemini 3.1 Flash Image)", ("0.0000005", "0.000003"), #"image","text"#),
        ("gemma-4-31b-it", "Gemma 4 31B", ("0.0000001", "0.0000004"), "text"), ("gemini-flash-latest", "Gemini Flash Latest", ("0.0000005", "0.000003"), "text"),
    ].map { ("google/" + $0.0, "Google: " + $0.1, $0.2, $0.3) }

    /// In the form of OpenRouter's own list
    static var list: Data {
        var all: [(slug: String, name: String, price: (String, String), makes: String)] = models.map { ($0.slug, $0.name, ("0.000003", "0.000015"), "text") }
        if CommandLine.arguments.contains("--many-models") { all += more.map { ($0.slug, $0.name, $0.price, "text") } }
        if CommandLine.arguments.contains("--groups") { all += grouped }
        let entries = all.map {
            #"{"id":"\#($0.slug)","name":"\#($0.name)","pricing":{"prompt":"\#($0.price.0)","completion":"\#($0.price.1)","input_cache_read":"0.0000003"},"context_length":200000,"architecture":{"input_modalities":["text","image"],"output_modalities":["\#($0.makes)"]},"supported_parameters":["tools"\#($0.slug.hasPrefix("cohere") ? "" : #","reasoning""#)],"endpoints":["/api/v1/chat/completions"]}"#
        }
        return Data(#"{"data":[\#(entries.joined(separator: ","))]}"#.utf8)
    }

    /// Grok is always offline, and with an argument the model in use as well
    private func isOffline(_ address: String) -> Bool { address.contains("/x-ai/") || CommandLine.arguments.contains("--offline") && address.contains("/claude-sonnet") }

    func send(_ request: HTTPRequest) async throws -> (Data, HTTPResponse) {
        try await Task.sleep(for: .milliseconds(200))
        func answer(_ text: String) -> (Data, HTTPResponse) { (Data(text.utf8), HTTPResponse(status: 200)) }
        if request.url.hasSuffix("/key") {
            guard request.headers["Authorization"] == "Bearer demo-key" else { return (Data(#"{"error":{"message":"No cookie auth credentials found"}}"#.utf8), HTTPResponse(status: 401)) }
            return answer(#"{"data":{"label":"Demo","limit_remaining":null}}"#)
        }
        if request.url.hasSuffix("/credits") {
            if CommandLine.arguments.contains("--secretive") { return (Data(#"{"error":{"message":"Only management keys can do this","code":403}}"#.utf8), HTTPResponse(status: 403)) }
            return answer(#"{"data":{"total_credits":20,"total_usage":\#(CommandLine.arguments.contains("--broke") ? 19.38 : 7.58)}}"#)
        }
        if request.url.hasSuffix("/models") { return (Self.list, HTTPResponse(status: 200)) }
        if request.url.hasSuffix("/endpoints") { return answer(#"{"data":{"endpoints":[{"uptime_last_5m":\#(isOffline(request.url) ? 0 : 99.5)}]}}"#) }
        return (Data(#"{"choices":[{"message":{"role":"assistant","content":"Demo title"},"finish_reason":"stop"}],"usage":{"prompt_tokens":10,"completion_tokens":3}}"#.utf8), HTTPResponse(status: 200))
    }

    /// One part of a long reply, with a bit of everything
    fileprivate static let long = """
    # #PART: how bread rises

    Bread rises because *yeast* makes gas. There are **three** things to know, each with its own rules:

    1. **Yeast** eats sugar and makes gas.
    2. **Gluten** holds that gas.
    3. **Heat** sets the shape.

    ## What to do

    - Mix the flour and water
      - Use warm water
      - Not hot water
    - Knead it for ten minutes

    - Let it rest

    1. First, warm the bowl.

       It should feel like your hand.

    2. Then add the flour.

    | Flour | Water |
    |:------|------:|
    | 500 g | 325 g |
    | 1 kg | 650 g |

    > A quote with **bold** words
    > over two lines

    ```swift
    let water = flour * 0.65
    print(water)
    ```

    The share is $w = 0.65$ of the flour, see [this page](https://example.com/bread) for `more`.

    ---

    ### In short

    Take your time - it is worth it.


    """

    func lines(_ request: HTTPRequest) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponse) {
        let body = request.body?.text ?? ""
        if body.contains("fail please") || body.contains("fail once") && failedOnce.withLock({ failed in defer { failed = true }; return !failed }) { return (AsyncThrowingStream { $0.yield(#"{"error":{"message":"The demo was asked to fail"}}"#); $0.finish() }, HTTPResponse(status: 400)) }
        let (stream, output) = AsyncThrowingStream.makeStream(of: String.self)
        let task = Task {
            func delta(_ json: String) { output.yield("data: {\"choices\":[{\"delta\":\(json)}]}"); output.yield("") }
            if body.contains("cut it short"), !body.contains("was cut off before its end") {
                for word in "This is only the first ha".split(separator: " ") { delta(#"{"content":"\#(word) "}"#) }
                output.yield(#"data: {"choices":[{"delta":{},"finish_reason":"length"}],"usage":{"prompt_tokens":640,"completion_tokens":6}}"#)
                output.yield("")
                output.yield("data: [DONE]")
                return output.finish()
            }
            for word in "Thinking about what was asked before answering it.".split(separator: " ") {
                delta(#"{"reasoning":"\#(word) "}"#)
                try await Task.sleep(for: .milliseconds(40))
            }
            if request.body?.text.contains("long reply") == true {
                for part in 1...(body.contains("brief") ? 4 : 16) {
                    for word in Self.long.replacing("#PART", with: "Part \(part)").split(separator: " ", omittingEmptySubsequences: false) {
                        let json = (try? JSONEncoder().encode(String(word) + " ")).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
                        delta("{\"content\":\(json)}")
                        try await Task.sleep(for: .milliseconds(35))
                    }
                }
            } else { for line in 1...12 {
                for word in "This is line \(line) of a made-up reply that arrives one word at a time.\\n\\n".split(separator: " ") {
                    delta(#"{"content":"\#(word) "}"#)
                    try await Task.sleep(for: .milliseconds(12))
                }
            } }
            output.yield(#"data: {"choices":[{"delta":{},"finish_reason":"stop"}],"usage":{"prompt_tokens":640,"completion_tokens":180,"cost":0.0046}}"#)
            output.yield("")
            output.yield("data: [DONE]")
            output.finish()
        }
        output.onTermination = { _ in task.cancel() }
        return (stream, HTTPResponse(status: 200))
    }
}
#endif
