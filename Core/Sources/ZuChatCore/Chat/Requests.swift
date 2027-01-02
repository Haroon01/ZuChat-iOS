import Foundation

/// Everything one reply needs, fixed when it starts
struct Turn: Sendable {
    var settings: Settings
    var chat: Chat
    var assistant: Assistant
    var model: Model
    var client: Client
    var tools: [Tool]
    var instructions: String
    var window: ContextWindow
    var store: Store
    var device: Device

    init(_ settings: Settings, _ models: ModelList, _ chat: Chat, _ store: Store, _ device: Device, _ transport: any Transport, memories: [MemoryFile]? = nil) throws {
        assistant = settings.assistant(of: chat)
        guard let model = settings.model(of: chat, in: models) else { throw APIError("No model is selected. Choose one in the text field.") }
        self.settings = settings
        self.chat = chat
        self.model = model
        self.store = store
        self.device = device
        client = try Self.client(settings, store, device, transport)
        window = settings.contextWindow(of: chat, model)
        tools = Self.tools(assistant, chat, model, store, device)
        instructions = Self.instructions(assistant, chat, assistant.memory ? try memories ?? store.memories(assistant.memoryID) : [], tools)
    }

    static func instructions(_ assistant: Assistant, _ chat: Chat, _ memories: [MemoryFile], _ tools: [Tool]) -> String {
        var text = ownPrompt(assistant, chat) ?? assistant.instructions
        if tools.contains(where: { $0.name == Proposal.toolName }) { text += "\n\n" + Prompts.proposing }
        // A model without tools asks in its reply
        if tools.contains(where: { $0.name == LocalTools.askUser }) { text = [text.nonBlank, Prompts.askUser].compactMap(\.self).joined(separator: "\n\n") }
        guard assistant.memory else { return text }
        return text + "\n" + MemoryPrompts.chat(memories) + (chat.isTemporary ? "\n" + Prompts.temporary + "\n" : "")
    }

    /// Instructions of the chat, which count instead of those of its assistant
    private static func ownPrompt(_ assistant: Assistant, _ chat: Chat) -> String? { assistant.allowsChatPrompt ? chat.systemPrompt?.nonBlank : nil }

    static func tools(_ assistant: Assistant, _ chat: Chat, _ model: Model?, _ store: Store, _ device: Device) -> [Tool] {
        guard model?.can(.tool) == true else { return [] }
        var tools = LocalTools.build(assistant.localTools, on: device)
        if !assistant.writesOwn, !chat.isTemporary, !assistant.setup.tracked.isBlank, ownPrompt(assistant, chat) == nil { tools.append(Proposal.tool(for: assistant.setup)) }
        if assistant.memory { tools += MemoryTools.build(store, bank: assistant.memoryID).filter { !chat.isTemporary || !MemoryTools.writes.contains($0.name) } }
        if assistant.recentChats { tools += [MemoryTools.recentChats(store, assistant.id), MemoryTools.search(store, [assistant.id])] }
        return tools
    }

    /// What every request holds beside the messages, in tokens
    static func overhead(_ instructions: String, _ tools: [Tool]) -> Int { tools.reduce(instructions.utf8.count / 4) { $0 + $1.guess } }

    static func client(_ settings: Settings, _ store: Store, _ device: Device, _ transport: any Transport) throws -> Client {
        guard !settings.apiKey.isBlank else { throw APIError("Add your OpenRouter key in Settings first") }
        return Client(settings.apiKey, transport: transport) { [files = store.files] text in
            Media(dataURL: text) ?? files.locate(text).flatMap(device.media)
        }
    }

    var parameters: Parameters {
        Parameters(
            model: model, temperature: assistant.temperature, topP: assistant.topP, maxTokens: assistant.maxTokens,
            reasoning: assistant.reasoning, tools: tools, sessionID: chat.id, streams: assistant.streams, caching: settings.caching(of: assistant)
        )
    }

    /// The messages as sent. Chats and summaries of them must start the same, or the prompt cache is missed.
    func request(_ messages: [Message]) -> ([Message], Message.Request?) {
        Documents.measure(messages, files: store.files, device: device)
        let share = messages.share(of: window, overhead: Self.overhead(instructions, tools))
        // A summary that stands in front says nothing about where the messages start
        let first = share.messages.first { !$0.isCheckpoint } ?? share.messages.first
        return (expanded(share.messages), first.map { Message.Request(first: $0.id, window: window.limit, estimate: share.estimate) })
    }

    /// The same for a reply, which may have to go on where it ended too early. Most models only answer something the user sent.
    func replyRequest(_ messages: [Message]) -> ([Message], Message.Request?) {
        var (request, beginning) = request(messages)
        if let last = messages.last, last.role == .assistant, let part = last.parts.last(where: \.isVisible), part.tool == nil { request.append(.user(Prompts.goOn)) }
        return (request, beginning)
    }

    private func expanded(_ messages: [Message]) -> [Message] {
        var history = messages.withContinuationHint()
        if assistant.timeReminder { history = history.withTimeReminders(minutes: assistant.timeReminderMinutes) }
        if !instructions.isBlank { history.insert(.system(instructions), at: 0) }

        let nickname = settings.display.nickname
        return history.map { message in
            var message = message
            for i in message.parts.indices {
                if let text = message.parts[i].text {
                    message.parts[i].kind = .text(device.placeholders.fill(text, model, assistant, nickname))
                }
            }
            message = Documents.expand(message, files: store.files, device: device)
            if message.role != .system, message.id != "reminder" { applyTemplate(&message) }
            return message.expandingNotices()
        }
    }

    private func applyTemplate(_ message: inout Message) {
        // The time it was sent, not now: the text must stay the same in every request
        for i in message.parts.indices {
            guard let text = message.parts[i].text else { continue }
            message.parts[i].kind = .text(assistant.rendered(text, role: message.role, at: message.createdAt))
        }
    }

    /// Changes to a reply: thinking tags, pictures to files, the assistant's regex rules
    func polish(_ parts: [Part], finished: Bool, startedAt: Date) -> [Part] {
        var parts = parts
        parts.separateThinking(finished: finished, startedAt: startedAt)
        for i in parts.indices {
            switch parts[i].kind {
            case .text(let text): parts[i].kind = .text(text.applying(assistant.regexes, to: .assistant, visual: false))
            case .reasoning(var reasoning):
                reasoning.text = reasoning.text.applying(assistant.regexes, to: .assistant, visual: false)
                parts[i].kind = .reasoning(reasoning)
            case .image(let url) where finished:
                guard let media = Media(dataURL: url), let data = Data(base64Encoded: media.base64) else { continue }
                let suffix = media.mime.split(separator: "/").last.map(String.init) ?? "png"
                if let name = try? store.files.save(data, extension: suffix == "jpeg" ? "jpg" : suffix) { parts[i].url = name }
            default: break
            }
        }
        return parts
    }

    func summarise(_ messages: [Message], extra: String, midTurn: Bool) async throws -> String {
        var prompt = Prompts.compress.replacingOccurrences(of: "$locale", with: Placeholders.locale)
        if midTurn { prompt += "\n\n" + Prompts.compressMidTurn }
        if !extra.isBlank { prompt += "\n\nAdditional instructions from user: " + extra }
        var parameters = parameters
        // The assistant's limit is meant for replies and would cut a long summary off
        parameters.maxTokens = nil
        parameters.streams = false
        let request = request(messages).0 + [.user(prompt)]
        let reply = try await Retry.run { try await client.reply(to: request, parameters) }
        record(reply.usage, for: .compression)
        guard reply.tools.isEmpty else { throw APIError("The model called a tool instead of writing a summary. Try again.") }
        var parts = reply.parts
        parts.separateThinking(finished: true, startedAt: .now)
        guard let summary = parts.compactMap(\.text).joined(separator: "\n").trimmed.nonBlank else {
            throw APIError("The model returned an empty summary")
        }
        return summary
    }

    func record(_ usage: Usage?, for source: UsageSource) {
        guard let usage else { return }
        try? store.record(usage, for: source, provider: OpenRouter.id, modelID: model.id, modelName: model.slug,
                          assistantID: assistant.id, chatID: chat.isTemporary ? nil : chat.id)
    }

    /// A short title from the last messages, written by Apple's model if that is chosen, or else by the fast model
    static func title(
        _ settings: Settings, _ models: ModelList, _ chat: Chat, _ store: Store, _ device: Device, _ transport: any Transport
    ) async throws -> String {
        let content = chat.messages.suffix(4).map { message in
            "[\(message.role.rawValue.uppercased())]: \(message.text.prefix(500))"
        }.joined(separator: "\n\n")
        if settings.titlesOnDevice, let title = (try? await device.title(content)).flatMap(tidy) { return title }
        try Task.checkCancellation()
        // Where Apple's model refuses or is not there, the chat's own one takes its place
        guard let model = settings.model(settings.titlesOnDevice ? nil : settings.fastModelID, in: models) ?? settings.model(of: chat, in: models) else {
            throw APIError("There is no model to write the title. Choose one in Settings, Models.")
        }
        let prompt = settings.titlePrompt.replacingOccurrences(of: "{locale}", with: Placeholders.locale)
            .replacingOccurrences(of: "{content}", with: content)
        let client = try client(settings, store, device, transport)
        let parameters = Parameters(model: model, reasoning: settings.titlesOnDevice ? .auto : settings.fastReasoning, sessionID: chat.id, streams: false)
        let reply = try await Retry.run { try await client.reply(to: [.user(prompt)], parameters) }
        if let usage = reply.usage {
            try? store.record(usage, for: .title, provider: OpenRouter.id, modelID: model.id, modelName: model.slug,
                              assistantID: chat.assistantID, chatID: chat.id)
        }
        var parts = reply.parts
        parts.separateThinking(finished: true, startedAt: .now)
        guard let title = parts.compactMap(\.text).joined(separator: " ").trimmed.nonBlank else {
            throw APIError("The model returned an empty title")
        }
        return String(title.prefix(200))
    }

    /// Small models like to add quotes, a full stop or an explanation
    static func tidy(_ answer: String) -> String? {
        guard var line = answer.split(whereSeparator: \.isNewline).map({ String($0).trimmed }).first(where: { !$0.isEmpty }) else { return nil }
        line = line.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”„‘’«»*#` "))
        if line.hasSuffix("."), !line.hasSuffix("...") { line.removeLast() }
        return line.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”„«»*` ")).nonBlank.map { String($0.prefix(200)) }
    }
}

extension Message {
    /// Notices are shown apart in the chat but reach the model as user text
    func expandingNotices() -> Message {
        var message = self
        for i in message.parts.indices {
            if case .notice(_, let text) = message.parts[i].kind { message.parts[i].kind = .text(text) }
        }
        return message
    }
}
