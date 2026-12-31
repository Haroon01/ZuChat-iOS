import Foundation
import Testing
@testable import ZuChatCore

@MainActor struct QuestionTests {
    private let input = js(["questions": [
        ["id": "place", "question": "Where?", "options": ["Coast", "Hills"], "selection_type": "single"],
        ["id": "likes", "question": "What?", "options": ["Walks", "Food", "Food"], "selection_type": "multi"],
        ["id": "car", "question": "By car?", "options": ["Yes", "No"], "allow_other": false],
        ["question": "Anything else?", "allow_other": false],
        ["id": "place", "question": "Where not?"],
    ]])

    @Test func reading() {
        let questions = Question.list(input)
        #expect(questions.map(\.kind) == [.single, .multi, .single, .text, .text])
        #expect(questions.map(\.isOpen) == [true, true, false, true, true], "Without options there is always a field")
        #expect(questions[1].options == ["Walks", "Food"])
        #expect(Set(questions.map(\.id)).count == 5)
        #expect(Question.list(["questions": "none"]).isEmpty && QuestionCards([:]).isAtEnd)
    }

    @Test func oneCardAfterTheOther() throws {
        var cards = QuestionCards(input)
        let all = cards.questions
        #expect(cards.question == all[0] && !cards.needsNext(all[0]) && !cards.showsField(all[0]))
        cards.pick("Coast", all[0])
        #expect(cards.question == all[1], "One choice goes on by itself")
        cards.pick("Food", all[1])
        cards.pick("Walks", all[1])
        #expect(cards.question == all[1] && cards.needsNext(all[1]))
        cards.writeOther(all[1])
        cards.write("Trains", all[1])
        #expect(cards.answer(all[1]) == "Walks, Food, Trains")
        cards.next()
        cards.back()
        cards.back()
        #expect(cards.step == 0 && cards.isPicked("Coast", all[0]) && cards.needsNext(all[0]), "Back at an answered one there is a way on")
        // Written instead of chosen
        cards.writeOther(all[0])
        #expect(cards.answer(all[0]) == nil && !cards.canGoOn(all[0]))
        cards.write(" The moon ", all[0])
        cards.next()
        cards.next()
        cards.skip()
        #expect(cards.showsField(all[3]))
        cards.write("Quiet please", all[3])
        cards.skip()
        cards.write("Rain", all[4])
        cards.next()
        #expect(cards.isAtEnd && cards.question == nil)
        #expect(cards.answer(all[3]) == nil, "Skipped, whatever was written")

        let result = try JSON(parsing: cards.result)
        #expect(result["answers"] == ["place": "The moon", "likes": "Walks, Food, Trains", "place-4": "Rain"])
        #expect(result["skipped"].array == ["car", .string(all[3].id)])
        #expect(QuestionCards.answer(all[0], in: cards.result) == "The moon" && QuestionCards.answer(all[2], in: cards.result) == nil)

        // One is changed at the end
        cards.change(all[2])
        #expect(cards.question == all[2])
        cards.pick("No", all[2])
        #expect(cards.isAtEnd && cards.answer(all[2]) == "No")
        cards.back()
        #expect(cards.question == all[4])
    }

    @Test func olderAnswersAreStillShown() {
        let question = Question.list(input)[0]
        #expect(QuestionCards.answer(question, in: #"{"answers":{"place":"Coast"}}"#) == "Coast")
        #expect(QuestionCards.answer(question, in: "Just text") == "Just text")
    }

    @Test func modelsAreToldToAsk() async throws {
        #expect(Settings().assistants.allSatisfy { $0.localTools.contains(.askUser) } && Assistant.new("New").localTools.contains(.askUser))
        #expect(!Assistant(raw: ["id": "old", "name": "Old"]).localTools.contains(.askUser), "Existing ones keep what they had")
        for (abilities, isTold) in [(["tools"], true), ([], false)] as [([JSON], Bool)] {
            var settings = testSettings()
            settings.assistants[0].localTools = [.askUser]
            settings.assistants[0].systemPrompt = "Be kind."
            var model = entry("test/model", "Test Model")
            model.set("supported_parameters", .array(abilities))
            let transport = FakeTransport([say("Hello")])
            let engine = try await testEngine(transport, settings, models: [model])
            let session = engine.newChat()
            engine.send([.text("Hi")], in: session)
            await finish(session)
            let system = transport.requests[0].body?["messages"][0]["content"].string ?? ""
            #expect(system.hasPrefix("Be kind.") && system.contains(Prompts.askUser) == isTold)
        }
    }
}
