import Foundation
import Testing
@testable import ZuChatCore

@MainActor struct ContextTests {
    /// Counts as 100 tokens
    private func text(_ number: Int) -> String { String(repeating: "\(number % 10)", count: 384) }

    private func reply(_ number: Int, to share: ContextShare, counted: Double = 1.2, window: Int) -> Message {
        var reply = Message.assistant(text(number))
        reply.lastUsage = Usage(prompt: Int(Double(share.estimate) * counted), completion: 100)
        reply.request = .init(first: share.messages[0].id, window: window, estimate: share.estimate)
        return reply
    }

    @Test func windows() {
        var model = testModel()
        model.contextLength = 8000
        #expect(ContextWindow(0, model) == ContextWindow(20000, model))
        #expect(ContextWindow(0, model).isMax && ContextWindow(0, model).limit == 8000)
        #expect(ContextWindow(5000, model).limit == 5000 && !ContextWindow(5000, model).isMax)
        // Nothing is known about the model
        #expect(ContextWindow(0, nil).limit == 0 && ContextWindow(5000, nil).limit == 5000)
        var settings = testSettings()
        settings.contextWindow = 5000
        let chat = Chat(assistantID: settings.assistants[0].id)
        #expect(settings.contextWindow(of: chat, model).limit == 5000)
        settings.assistants[0].contextWindow = 0
        #expect(settings.contextWindow(of: chat, model).isMax)
        settings.assistants[0].contextWindow = nil
        #expect(settings.contextWindow(of: chat, model).limit == 5000)
    }

    @Test func oldMessagesAreLeftOutInSteps() {
        let window = ContextWindow(2000, nil)
        var messages: [Message] = [], starts: [ID] = []
        for round in 0..<40 {
            messages.append(.user(text(round)))
            let share = messages.share(of: window, overhead: 200)
            #expect(share.tokens <= 2000 && share.tokens > 0)
            #expect(share.messages.last?.id == messages.last?.id && share.messages[0].role == .user)
            if starts.last != share.messages[0].id { starts.append(share.messages[0].id) }
            messages.append(reply(round, to: share, window: 2000))
        }
        // Not with every message, as the cache of the provider starts anew each time
        #expect(starts.count > 5 && starts.count < 20)
        // Another window counts at once, in both directions
        #expect(messages.share(of: ContextWindow(0, nil), overhead: 200).messages.count == 80)
        #expect(messages.share(of: ContextWindow(100_000, nil), overhead: 200).messages.count == 80)
        #expect(messages.share(of: ContextWindow(500, nil), overhead: 200).tokens <= 500)
        // One that is too long by itself is sent all the same, and nothing else
        messages.append(.user(String(repeating: "a", count: 9000)))
        #expect(messages.share(of: window, overhead: 200).messages.count == 1)
    }

    @Test func goesByWhatOpenRouterCounted() {
        let most = ContextWindow(0, nil)
        var messages = [Message.user(text(1))]
        let share = messages.share(of: most, overhead: 100)
        #expect(share.tokens == 200 && share.estimate == 200)
        messages.append(reply(2, to: share, counted: 2, window: 0))
        #expect(messages.share(of: most, overhead: 100).tokens == 600)
        // Replies of older versions have nothing to compare with but the chat itself
        messages[1].request = nil
        #expect(messages.share(of: most, overhead: 100).tokens == 600)
        // A shorter chat is smaller at once
        messages.removeLast()
        #expect(messages.share(of: most, overhead: 100).tokens == 200)
    }

    @Test func startsAtTheSummary() {
        var messages = (0..<30).map { $0 % 2 == 0 ? Message.user(text($0)) : .assistant(text($0)) }
        messages[20].isCheckpoint = true
        let all = messages.share(of: ContextWindow(0, nil), overhead: 0)
        #expect(all.messages.count == 10 && all.tokens == 1000)
        // The summary itself stays when messages after it are left out
        let few = messages.share(of: ContextWindow(500, nil), overhead: 0)
        #expect(few.messages[0].isCheckpoint && few.messages.count < 6 && few.messages[1].role == .user)
    }

    /// The label at the top of a chat and the requests go by the same
    @Test func theLabelFollowsTheRequests() async throws {
        var settings = testSettings()
        settings.contextWindow = 1000
        settings.assistants[0].systemPrompt = "Be brief."
        settings.assistants[0].localTools = []
        let transport = FakeTransport((0..<12).map { _ in say(text(1), prompt: 0, completion: 0) })
        let engine = try await testEngine(transport, settings)
        let session = engine.newChat()
        #expect(engine.context(of: session).tokens == 0)
        session.draft = text(0)
        #expect(engine.context(of: session).tokens > 100)
        session.draft = ""
        for round in 0..<12 {
            engine.send([.text(text(round))], in: session)
            await finish(session)
            let use = engine.context(of: session)
            #expect(use.window.limit == 1000 && use.tokens <= 1000)
        }
        let sent = try #require(transport.requests.last?.body?["messages"].array)
        #expect(sent.count < 12 && sent[0]["role"].string == "system" && sent[1]["role"].string == "user")
        // What was left out is still in the chat
        #expect(session.chat.nodes.count == 24)
        let before = engine.context(of: session).tokens
        engine.settings.contextWindow = 0
        #expect(engine.context(of: session).tokens > before && engine.context(of: session).window.limit == 200_000)
    }

    @Test func howARequestBeganIsSaved() {
        var message = Message.assistant("Yes")
        message.request = .init(first: "a", window: 500, estimate: 300)
        #expect(Message(json: message.json).request == message.request)
    }
}
