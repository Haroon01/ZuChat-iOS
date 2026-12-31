import Foundation
import Testing
@testable import ZuChatCore

@MainActor struct SetupTests {
    private static let list = "Films to watch:\nDune\nAlien\n\nWatched:\nHeat"

    private func setup(_ list: String = list) -> Setup {
        var setup = Setup()
        setup.track(list, on: "2026-01-01")
        return setup
    }

    private func proposal(_ action: String, _ line: String = "", new: String = "", below: String = "") -> JSON {
        ["question": "Shall I?", "action": .string(action), "line": .string(line), "new_line": .string(new), "below": .string(below)]
    }

    @Test func instructions() {
        #expect(Setup().text.isEmpty, "Nothing is made up")
        var setup = Setup()
        setup.role = " A cook. "
        setup.asksFollowUps = false
        #expect(setup.text == "## Your role\nA cook.\n\n## Your replies\n- \(Prompts.noFollowUps)")
        setup.praisesLess = true
        setup.usesFewerEmoji = true
        #expect(setup.text.contains(Prompts.lessPraise) && setup.text.contains(Prompts.fewerEmoji))
    }

    @Test func daysOfTheLines() {
        var setup = setup()
        setup.track(Self.list + "\nJaws", on: "2026-02-02")
        #expect(setup.text.contains("Films to watch:\nDune (2026-01-01)\nAlien (2026-01-01)\n\nWatched:\nHeat (2026-01-01)\nJaws (2026-02-02)"))
        setup.track("Dune", on: "2026-03-03")
        #expect(setup.days == ["Dune": "2026-01-01"], "Lines that are gone leave nothing behind")
    }

    @Test func ownTextStays() {
        let old = Assistant(raw: ["id": "old", "systemPrompt": "Word for word."])
        #expect(old.writesOwn && old.instructions == "Word for word.")
        var new = Assistant.new("New")
        #expect(!new.writesOwn && new.instructions.isEmpty)
        new.setup.role = "Helper"
        #expect(new.instructions.contains("Helper") && new.systemPrompt.isEmpty)
        new.writesOwn = true
        #expect(new.instructions.isEmpty)
        // Also with nothing written yet, and after a round through the file
        #expect(Assistant(raw: new.raw).writesOwn)
    }

    @Test func changes() {
        func after(_ json: JSON, _ list: String = Self.list) -> String? { Proposal(json)?.applied(to: list)?.text }
        #expect(after(proposal("add", new: "Jaws", below: "Alien")) == "Films to watch:\nDune\nAlien\nJaws\n\nWatched:\nHeat")
        #expect(after(proposal("move", "Dune (2026-01-01)", below: "watched:")) == "Films to watch:\nAlien\n\nWatched:\nDune\nHeat")
        #expect(after(proposal("move", "Heat", below: "Films to watch:")) == "Films to watch:\nHeat\nDune\nAlien\n\nWatched:")
        #expect(after(proposal("remove", "Alien")) == "Films to watch:\nDune\n\nWatched:\nHeat")
        #expect(after(proposal("change", "I play: chess, go", new: "I play: chess"), "I play: chess, go") == "I play: chess")
        // Nothing to go by, nothing new, or nothing to do
        for json in [proposal("add", new: "Jaws"), proposal("add", new: "Jaws", below: "Books"), proposal("add", new: "dune", below: "Watched:"), proposal("move", "Jaws", below: "Watched:"),
                     proposal("move", "Dune", below: "Films to watch:"), proposal("remove", ""), proposal("change", "Dune", new: "Dune"), proposal("forget", "Dune"), [:]] {
            #expect(after(json) == nil)
        }
        var setup = setup()
        let isMade = setup.apply(Proposal(proposal("move", "Dune", below: "Watched:"))!, on: "2026-05-05")
        #expect(isMade && setup.days["Dune"] == "2026-05-05" && setup.days["Alien"] == "2026-01-01")
    }

    private func start(_ answers: FakeTransport.Answer...) async throws -> (Engine, Session, FakeTransport) {
        var settings = testSettings()
        settings.assistants[0].setup = setup()
        let transport = FakeTransport(answers)
        let engine = try await testEngine(transport, settings)
        let session = engine.newChat()
        engine.send([.text("I saw Dune")], in: session)
        await finish(session)
        return (engine, session, transport)
    }

    /// A reply with a card below its text
    private func offer(_ json: JSON) -> FakeTransport.Answer {
        guard case .lines(let text) = say("Good film."), case .lines(let tool) = call(Proposal.toolName, json) else { return .hang }
        return .lines(text.prefix(2) + tool)
    }

    @Test func approving() async throws {
        let (engine, session, transport) = try await start(offer(proposal("move", "Dune", below: "Watched:")), say("Yes?"))
        let system = transport.requests[0].body?["messages"][0]["content"].string ?? ""
        #expect(system.contains("<tracked_list>") && system.contains(Prompts.proposing))
        #expect(!session.isRunning && !session.chat.isAwaitingApproval, "The reply is over, whatever becomes of the card")
        let tool = try #require(session.chat.messages.last?.tools.first)
        #expect(tool.isPending && Proposal.outcome(of: tool) == nil)

        engine.decide(.approved, tool: tool.id, in: session)
        #expect(!session.isRunning && transport.requests.count == 1, "Nothing more is asked of the model")
        #expect(engine.settings.assistants[0].setup.tracked == "Films to watch:\nAlien\n\nWatched:\nDune\nHeat")
        #expect(session.chat.messages.last?.tools.first.flatMap(Proposal.outcome) == .made)

        engine.send([.text("Thanks")], in: session)
        await finish(session)
        let sent = transport.requests[1].body?.text ?? ""
        #expect(sent.contains("the list was changed") && sent.contains(DateText.local(.now).prefix(10)), "The next request knows")
    }

    @Test func dismissingAndGoingOn() async throws {
        let (engine, session, transport) = try await start(offer(proposal("remove", "Dune")), offer(proposal("remove", "Heat")), say("Fine."))
        let first = try #require(session.chat.messages.last?.tools.first)
        engine.decide(.denied(""), tool: first.id, in: session)
        #expect(!session.isRunning && session.chat.messages.last?.tools.first.flatMap(Proposal.outcome) == .dismissed)
        for text in ["More", "And more"] {
            engine.send([.text(text)], in: session)
            await finish(session)
        }
        #expect(transport.requests.count == 3 && session.chat.messages[3].tools.first.flatMap(Proposal.outcome) == .passed)
        #expect(engine.settings.assistants[0].setup.tracked == Self.list)
    }

    @Test func impossibleOnesGoBackToTheModel() async throws {
        let (_, session, transport) = try await start(offer(proposal("remove", "Jaws")), say("Never mind."))
        #expect(transport.requests.count == 2 && session.chat.messages.last?.text.contains("Never mind.") == true)
        #expect(!session.chat.isAwaitingApproval)
    }

    @Test func onlyForListsOfTheUser() {
        func offers(_ change: (inout Assistant, inout Chat) -> Void) -> Bool {
            var assistant = Assistant.new("A"), chat = Chat(assistantID: assistant.id)
            assistant.setup = setup()
            change(&assistant, &chat)
            let store = try! Store(temporaryFolder())
            return Turn.tools(assistant, chat, testModel(), store, Device()).contains { $0.name == Proposal.toolName }
        }
        #expect(offers { _, _ in })
        #expect(!offers { assistant, _ in assistant.setup.tracked = "" })
        #expect(!offers { assistant, _ in assistant.writesOwn = true })
        #expect(!offers { _, chat in chat.isTemporary = true })
        #expect(!offers { assistant, chat in (assistant.allowsChatPrompt, chat.systemPrompt) = (true, "Something else") })
    }

    @Test func memoryPrompt() {
        var settings = Settings()
        #expect(settings.memoryPrompt == Prompts.memory && settings.isWelcomed == nil)
        settings.memoryPrompt = "Only birthdays."
        #expect(MemoryPrompts.consolidation(settings.memoryPrompt, fullReview: true) == "Only birthdays.\n\n" + Prompts.fullReview)
        settings.memoryPrompt = ""
        #expect(settings.memoryPrompt.isEmpty && MemoryPrompts.consolidation("", fullReview: false) == Prompts.memory)
        settings.memoryPrompt = Prompts.memory
        #expect(settings.raw["iosMemoryPrompt"].isNull)
    }
}
