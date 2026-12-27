import Foundation

/// Everything one reply needs, fixed when it starts
struct Turn: Sendable {
    var settings: Settings
    var chat: Chat
    var assistant: Assistant
    var model: Model
    var client: Client
    var tools: [Tool]
    var memories: [MemoryFile]
    var store: Store
    var device: Device

    init(_ settings: Settings, _ chat: Chat, _ store: Store, _ device: Device, _ transport: any Transport) throws {
        assistant = settings.assistant(of: chat)
        guard let model = settings.model(of: chat) else { throw APIError("No chat model is selected. Choose one below the message box.") }
        guard let provider = settings.provider(of: model) else { throw APIError("The provider of \(model.name) was not found") }
        self.settings = settings
        self.chat = chat
        self.model = model
        self.store = store
        self.device = device
        client = Self.client(provider, store, device, transport)
        memories = assistant.memory ? try store.memories(assistant.memoryID) : []
        tools = []
        guard model.can(.tool) else { return }
        tools = LocalTools.build(assistant.localTools, on: device)
        if assistant.memory { tools += MemoryTools.build(store, bank: assistant.memoryID) }
        if assistant.recentChats { tools += [MemoryTools.recentChats(store, assistant.id), MemoryTools.search(store, [assistant.id])] }
    }

    static func client(_ provider: Provider, _ store: Store, _ device: Device, _ transport: any Transport) -> Client {
        Client(provider, transport: transport) { [files = store.files] text in
            Media(dataURL: text) ?? files.locate(text).flatMap(device.media)
        }
    }

    var parameters: Parameters {
        Parameters(
            model: model, temperature: assistant.temperature, topP: assistant.topP, maxTokens: assistant.maxTokens,
            reasoning: assistant.reasoning, tools: tools, sessionID: chat.id, streams: assistant.streams
        )
    }

    /// The messages as sent. Chats and summaries of them must start the same, or the provider's cache is missed.
    func request(_ messages: [Message]) -> [Message] {
        var system = assistant.allowsChatPrompt ? chat.systemPrompt?.nonBlank ?? assistant.systemPrompt : assistant.systemPrompt
        if assistant.memory { system += "\n" + MemoryPrompts.chat(memories) }
        var history = messages.limited(to: assistant.contextLimit).withContinuationHint()
        if assistant.timeReminder { history = history.withTimeReminders(minutes: assistant.timeReminderMinutes) }
        if !system.isBlank { history.insert(.system(system), at: 0) }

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
        let sent = DateText.local(message.createdAt)
        for i in message.parts.indices {
            guard let text = message.parts[i].text else { continue }
            message.parts[i].kind = .text(Template.render(assistant.template, [
                "message": text, "role": message.role.rawValue,
                "date": String(sent.prefix(10)), "time": String(sent.dropFirst(11).prefix(8)),
            ]))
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
        let request = request(messages) + [.user(prompt)]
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
        try? store.record(usage, for: source, provider: client.provider.id, modelID: model.id, modelName: model.slug,
                          assistantID: assistant.id, chatID: chat.id)
    }

    /// A short title from the last messages, written by the fast model
    static func title(
        _ settings: Settings, _ chat: Chat, _ store: Store, _ device: Device, _ transport: any Transport
    ) async throws -> String {
        guard let model = settings.model(settings.fastModelID) ?? settings.model(of: chat), let provider = settings.provider(of: model) else {
            throw APIError("The fast model was not found. Choose one in Settings, Default Model and Prompt.")
        }
        let content = chat.messages.suffix(4).map { message in
            "[\(message.role.rawValue.uppercased())]: \(message.text.prefix(500))"
        }.joined(separator: "\n\n")
        let prompt = settings.titlePrompt.replacingOccurrences(of: "{locale}", with: Placeholders.locale)
            .replacingOccurrences(of: "{content}", with: content)
        let client = client(provider, store, device, transport)
        let parameters = Parameters(model: model, reasoning: settings.fastReasoning, sessionID: chat.id, streams: false)
        let reply = try await Retry.run { try await client.reply(to: [.user(prompt)], parameters) }
        if let usage = reply.usage {
            try? store.record(usage, for: .title, provider: provider.id, modelID: model.id, modelName: model.slug,
                              assistantID: chat.assistantID, chatID: chat.id)
        }
        var parts = reply.parts
        parts.separateThinking(finished: true, startedAt: .now)
        guard let title = parts.compactMap(\.text).joined(separator: " ").trimmed.nonBlank else {
            throw APIError("The model returned an empty title")
        }
        return String(title.prefix(200))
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
