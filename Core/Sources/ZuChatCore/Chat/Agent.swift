import Foundation

/// How often a failed request is sent again
enum Retry {
    static let count = 3

    /// Seconds to wait before a retry, or nil when trying again cannot help
    static func delay(after error: any Error, attempt: Int) -> Double? {
        guard attempt < count, !(error is CancellationError) else { return nil }
        if let error = error as? APIError {
            // OpenRouter is busy rather than refusing
            guard error.status == 429, error.limitSource == "openrouter_admission_control" else { return nil }
            return min(error.retryAfter ?? [5, 15, 30][attempt], 60)
        }
        guard let error = error as? URLError, error.code != .cancelled else { return nil }
        return [1, 2, 4][attempt]
    }

    static func run<T: Sendable>(
        _ notify: (String?) async -> Void = { _ in }, _ work: () async throws -> T
    ) async throws -> T {
        var attempt = 0
        while true {
            do {
                let result = try await work()
                return result
            } catch {
                try Task.checkCancellation()
                guard let delay = delay(after: error, attempt: attempt) else { throw error }
                attempt += 1
                await notify("\(reason(error)), retrying (\(attempt)/\(count))")
                try await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private static func reason(_ error: any Error) -> String {
        switch (error as? URLError)?.code {
        case nil: "OpenRouter is busy"
        case .cannotFindHost, .dnsLookupFailed: "Server not found"
        case .timedOut: "Connection timed out"
        case .notConnectedToInternet, .cannotConnectToHost: "No connection"
        default: "Connection lost"
        }
    }
}

/// Asks the model, runs the tools it calls, and repeats until it has nothing left to call
struct Agent: Sendable {
    enum Ending { case finished, awaitingApproval, paused, stepLimit }

    var client: Client
    var parameters: Parameters
    var maxSteps = 256
    /// Messages as sent for one step, from the messages of the chat, and how that request begins
    var prepare: @Sendable ([Message]) async throws -> ([Message], Message.Request?) = { ($0, nil) }
    /// Changes to newly received parts; true once they are complete
    var polish: @Sendable ([Part], Bool) async -> [Part] = { parts, _ in parts }
    var record: @Sendable (Usage) async -> Void = { _ in }
    var shouldPause: @Sendable (Message) async -> Bool = { _ in false }
    var status: @Sendable (String?) async -> Void = { _ in }
    var update: @Sendable (Message) async -> Void

    func run(_ history: [Message]) async throws -> (Message, Ending) {
        var message: Message
        var earlier = history
        if let last = history.last, last.role == .assistant {
            message = last
            // Left by a reply that ended too early
            message.dropLastThinking()
            earlier.removeLast()
        } else {
            message = Message(role: .assistant, parts: [], modelID: parameters.model.id)
            message.modelSlug = parameters.model.slug
            message.modelName = parameters.model.name
        }
        for _ in 0..<maxSteps {
            // Tools the user has decided about come before the next request
            if message.tools.contains(where: { !$0.isExecuted }) {
                guard try await runTools(&message) else { return (message, .awaitingApproval) }
                if await shouldPause(message) { return (message, .paused) }
            }
            try Task.checkCancellation()
            message = try await step(message, earlier)
            await update(message)
            if !message.tools.contains(where: { !$0.isExecuted }) { return (message, .finished) }
            for tool in message.tools where !tool.isExecuted && tool.approval == .auto {
                if self.tool(tool.name)?.needsApproval(tool.arguments) == true {
                    message.updateTool(tool.id) { $0.approval = .pending }
                }
            }
            await update(message)
        }
        return (message, .stepLimit)
    }

    private func tool(_ name: String) -> Tool? { parameters.tools.first { $0.name == name } }

    private func step(_ base: Message, _ earlier: [Message]) async throws -> Message {
        let start = Date.now
        let (request, beginning) = try await prepare(base.parts.isEmpty ? earlier : earlier + [base])
        let reply = try await Retry.run(status) {
            // A retry starts again from the message as it was before this step
            var shownAt = ContinuousClock.now - .seconds(1)
            return try await client.reply(to: request, parameters) { reply in
                // Drawing every token of a fast model would keep the phone busy for nothing
                guard reply.isFinished || ContinuousClock.now - shownAt > .milliseconds(40) else { return }
                shownAt = .now
                await status(nil)
                var shown = base
                shown.add(await polish(reply.parts, false))
                await update(shown)
            }
        }
        await status(nil)
        var message = base
        message.add(await polish(reply.parts, true))
        message.isCutOff = reply.finishReason == "length" && reply.tools.isEmpty
        message.citations += reply.citations.filter { new in !message.citations.contains { $0.url == new.url } }
        message.finishReasoning()
        message.finishedAt = .now
        message.stepCount = (message.stepCount ?? 0) + 1
        message.generationMillis = (message.generationMillis ?? 0) + Int(Date.now.timeIntervalSince(start) * 1000)
        if let usage = reply.usage {
            message.usage = (message.usage ?? Usage()) + usage
            message.lastUsage = usage
            message.request = beginning
            await record(usage)
        }
        guard !message.isEmpty else { throw APIError("The model returned an empty reply") }
        return message
    }

    /// False when some are still waiting for the user
    private func runTools(_ message: inout Message) async throws -> Bool {
        for call in message.tools where !call.isExecuted && !call.isPending {
            try Task.checkCancellation()
            message.updateTool(call.id) { $0.startedAt = .now }
            await update(message)
            let output: [Part]
            switch call.approval {
            case .denied(let reason):
                let text = "Tool execution denied by user. Reason: \(reason.nonBlank ?? "No reason provided")"
                output = [.text(JSON.object(["error": .string(text)]).text)]
            case .answered(let answer): output = [.text(answer)]
            default: output = try await run(call)
            }
            message.updateTool(call.id) {
                $0.output = output.isEmpty ? [.text("(no output)")] : output
                $0.finishedAt = .now
            }
            await update(message)
        }
        return !message.tools.contains(where: \.isPending)
    }

    private func run(_ call: ToolCall) async throws -> [Part] {
        func failure(_ text: String) -> [Part] { [.text(JSON.object(["error": .string(text)]).text)] }
        guard let tool = tool(call.name) else { return failure("Tool \(call.name) not found") }
        guard call.input.isBlank || (try? JSON(parsing: call.input)) != nil else {
            return failure("The tool input is not valid JSON")
        }
        do {
            return try await tool.run(call.arguments)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return failure(error.localizedDescription)
        }
    }
}
