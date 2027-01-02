import XCTest

/// The first open, the questions of an assistant, and the lists it keeps
final class SetupTests: Walk {
    @MainActor private func text(_ start: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch }

    /// A field for more than one line
    @MainActor private func field(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d)", name, XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue)).firstMatch
    }

    @MainActor func testFirstOpen() {
        launch(["--fresh", "--light"])
        XCTAssertTrue(app.buttons["Get Started"].waitForExistence(timeout: 30), "Nobody is welcomed")
        XCTAssertTrue(app.buttons["Restore a Backup"].exists)
        picture("welcome 1 start")
        tap("Get Started")
        let key = app.secureTextFields["API Key"], next = app.buttons["Continue"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        XCTAssertFalse(next.isEnabled, "It goes on without a key")
        key.tap()
        key.typeText("wrong")
        XCTAssertTrue(text("That key").waitForExistence(timeout: 10))
        XCTAssertFalse(next.isEnabled, "It goes on with a key that does not work")
        picture("welcome 2 wrong key")
        key.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "demo-key")
        XCTAssertTrue(text("Connected").waitForExistence(timeout: 10))
        picture("welcome 3 key")
        next.tap()

        XCTAssertTrue(text("Choose Your Models").waitForExistence(timeout: 5))
        let model = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Default Model'")).firstMatch
        XCTAssertTrue(model.label.contains("Select Model"), "A model is chosen already: \(model.label)")
        picture("welcome 4 models")
        model.tap()
        XCTAssertTrue(app.staticTexts["Select Model"].waitForExistence(timeout: 5))
        tap("Anthropic")
        tap("Claude Sonnet")
        XCTAssertTrue(app.buttons["Favourite"].waitForExistence(timeout: 5), "No model was chosen")
        tap("Close")
        XCTAssertTrue(app.staticTexts["Select Model"].waitForNonExistence(timeout: 5), "The models did not close")
        app.swipeUp()
        picture("welcome 5 models end")
        tap("Continue")

        XCTAssertTrue(text("Set Up Your First Assistant").waitForExistence(timeout: 5))
        picture("welcome 6 assistant")
        let role = field("What is my role?")
        XCTAssertTrue(role.waitForExistence(timeout: 5))
        role.tap()
        role.typeText("A gardener")
        picture("welcome 7 typing")
        app.swipeUp()
        app.swipeUp()
        picture("welcome 8 assistant end")
        tap("Done")

        XCTAssertTrue(app.buttons["Conversation list"].waitForExistence(timeout: 10), "It does not lead into a chat")
        XCTAssertTrue(app.buttons["Chat Model: Claude Sonnet"].waitForExistence(timeout: 5), "The chat has another model")
        picture("welcome 9 chat")
        // Settings are written a moment later
        Thread.sleep(forTimeInterval: 1.5)
        app.terminate()
        start("--fresh", "--keep", "--light")
        XCTAssertFalse(app.buttons["Get Started"].exists, "It comes a second time")
    }

    @MainActor func testQuestionsOfAnAssistant() {
        start("--light", "--lists")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        tap("Default Assistant")
        tap("Instructions")
        let tone = field("How should I sound?")
        XCTAssertTrue(tone.waitForExistence(timeout: 5), "There are no questions")
        tone.tap()
        tone.typeText("Calm")
        picture("setup 1 questions")
        tap("Advanced")
        tap("See What’s Sent")
        XCTAssertTrue(app.navigationBars["What’s Sent"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Calm' AND label CONTAINS 'A friend who knows films'")).firstMatch.exists, "The answers are not in it")
        picture("setup 2 sent")
        app.navigationBars["What’s Sent"].buttons["Done"].tap()
        tap("Write It Myself")
        XCTAssertTrue(app.buttons["Use the Questions"].waitForExistence(timeout: 5))
        picture("setup 3 own text")
        tap("Use the Questions")
        XCTAssertTrue(tone.waitForExistence(timeout: 5))
        XCTAssertEqual(tone.value as? String, "Calm", "The answers are gone")
        back()
        back()
        // One that was written before there were questions
        tap("Cook")
        tap("Instructions")
        XCTAssertTrue(app.buttons["Use the Questions"].waitForExistence(timeout: 5), "Written instructions were replaced")
        picture("setup 4 written before")
    }

    /// The text of "Cook", which was written before there were questions
    @MainActor private func openOwnText(_ arguments: String...) -> XCUIElement {
        start(["--light"] + arguments)
        openDrawer()
        tap("Settings")
        tap("Assistants")
        tap("Cook")
        tap("Instructions")
        let text = field("Instructions")
        XCTAssertTrue(text.waitForExistence(timeout: 5), "There is no field for the text")
        return text
    }

    @MainActor private var tick: XCUIElement { app.navigationBars.buttons["Done Editing"].firstMatch }
    @MainActor private func words(_ text: XCUIElement) -> String { text.value as? String ?? "" }
    @MainActor private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    /// Above the keyboard, which a swipe over the whole screen would touch
    @MainActor private func drag(_ from: Double, _ to: Double, _ speed: Double, rest: Double = 0) {
        at(0.5, from).press(forDuration: 0.03, thenDragTo: at(0.5, to), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: rest)
    }

    /// The row with the names follows right below the text
    @MainActor private func hasNoGap(_ text: XCUIElement, line: UInt = #line) {
        let gap = app.staticTexts["Tap to insert:"].firstMatch.frame.minY - text.frame.maxY
        XCTAssertTrue((-2...45).contains(gap), "A blank space of \(gap) below the text", line: line)
    }

    @MainActor private func waitForKeyboard(line: UInt = #line) {
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30), "There is no keyboard", line: line)
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Thousands of words: a fixed height until it is tapped, then all of it, and no letter takes long
    @MainActor func testLongInstructions() {
        let text = openOwnText("--long-prompt"), window = app.windows.firstMatch.frame
        Thread.sleep(forTimeInterval: 1)
        picture("long 1 closed")
        let closed = text.frame
        XCTAssertTrue(closed.height > 120 && closed.height < 260, "It has no fixed height: \(closed.height)")
        hasNoGap(text)
        XCTAssertFalse(app.buttons["Full screen"].exists)
        XCTAssertFalse(tick.exists)

        forget("letters.txt")
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 14)).tap()
        waitForKeyboard()
        picture("long 2 open")
        print("LONG closed \(closed), open \(text.frame)")
        XCTAssertGreaterThan(text.frame.height, 4000, "It does not show all of its text")
        XCTAssertEqual(text.frame.minY, closed.minY, accuracy: 5, "Its first line moved")
        XCTAssertTrue(tick.exists, "There is no tick")
        let began = Date.now
        text.typeText("Quick brown foxes jump over lazy dogs")
        print("LONG typing took \(Date.now.timeIntervalSince(began)) s")
        let times = (written("letters.txt") ?? "").split(separator: "\n").compactMap { Double($0) }.sorted()
        print("LONG letters in ms: \(times)")
        XCTAssertGreaterThan(times.count, 20, "No letters were measured")
        XCTAssertLessThan(times.isEmpty ? 999 : times[times.count / 2], 30, "A letter takes long")
        XCTAssertTrue(words(text).contains("Quick brown foxes jump over lazy dogs"))

        // A new line makes it one line higher
        let before = text.frame.height
        text.typeText("\n")
        Thread.sleep(forTimeInterval: 0.6)
        let grown = text.frame.height - before
        XCTAssertTrue((15...50).contains(grown), "A line made it \(grown) higher")
        picture("long 3 typed")

        // All the way down: the text ends where the row ends
        let last = app.staticTexts["Tap to insert:"].firstMatch
        for _ in 0..<40 where !(last.exists && last.frame.maxY < window.height * 0.55) { drag(0.5, 0.2, last.exists ? 300 : 3000) }
        Thread.sleep(forTimeInterval: 1)
        picture("long 4 end")
        hasNoGap(text)
        // Lines that are added at the end stay above the keyboard
        at(0, 0).withOffset(CGVector(dx: window.midX, dy: text.frame.maxY - 10)).tap()
        waitForKeyboard()
        for i in 1...8 { text.typeText("\nLine \(i)") }
        Thread.sleep(forTimeInterval: 1)
        picture("long 5 typed at the end")
        let keyboard = app.keyboards.firstMatch.frame
        XCTAssertLessThan(text.frame.maxY, keyboard.minY + 4, "The cursor is behind the keyboard")
        XCTAssertGreaterThan(text.frame.maxY, 200, "The cursor is above the screen")
        XCTAssertTrue(words(text).hasSuffix("The last line.\nLine 1\nLine 2\nLine 3\nLine 4\nLine 5\nLine 6\nLine 7\nLine 8"), "It was typed somewhere else: \(words(text).suffix(120))")

        // Swiped down, the keyboard makes room for reading: the text stays open and where it is
        let high = text.frame.height
        drag((keyboard.minY - 60) / window.height, 0.99, 500, rest: 0.1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard stays")
        Thread.sleep(forTimeInterval: 1.5)
        picture("long 6 without the keyboard")
        XCTAssertEqual(text.frame.height, high, accuracy: 1, "It closed with the keyboard")
        XCTAssertLessThan(text.frame.minY, -1000, "It went back to the beginning")
        XCTAssertTrue(tick.exists, "The tick went with the keyboard")
        // Reading further up, then a tap to change something there
        for _ in 0..<2 { drag(0.35, 0.75, 800, rest: 0.1) }
        Thread.sleep(forTimeInterval: 1.5)
        let reading = text.frame.minY
        at(0.4, 0.35).tap()
        waitForKeyboard()
        XCTAssertEqual(text.frame.minY, reading, accuracy: 30, "The text moved away from the finger")
        text.typeText(" Changed here ")
        picture("long 7 changed")

        // The tick closes it, and its beginning is there as before
        tick.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard stays")
        XCTAssertTrue(tick.waitForNonExistence(timeout: 3), "The tick stays")
        Thread.sleep(forTimeInterval: 1)
        picture("long 8 closed again")
        print("LONG closed again \(text.frame)")
        XCTAssertEqual(text.frame.height, closed.height, accuracy: 1)
        XCTAssertTrue(text.frame.minY > 40 && text.frame.maxY < window.height, "The field is off the screen: \(text.frame)")
        hasNoGap(text)

        // Nothing is lost
        back()
        tap("Instructions")
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(words(text).contains("Quick brown foxes") && words(text).contains("Changed here") && words(text).hasSuffix("Line 8"), "What was typed is gone")
    }

    /// The height stays until there are more lines than fit, and nothing is lost whatever comes right after typing
    @MainActor func testShortInstructions() {
        let text = openOwnText(), closed = text.frame.height
        picture("own 1 short")
        tap("Date: {{cur_date}}")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(words(text).hasSuffix("UK ingredients.{{cur_date}}"), "It is not at the end: \(words(text))")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        // To the right of a short last line, which puts the cursor at its end
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()
        waitForKeyboard()
        XCTAssertEqual(text.frame.height, closed, accuracy: 1, "A short text made it higher")
        text.typeText(" one")
        // In the middle of typing
        tap("Date: {{cur_date}}")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(words(text).hasSuffix("{{cur_date}} one{{cur_date}}"), "Letters are gone: \(words(text))")
        text.typeText(String(repeating: "\nMore", count: 10))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(text.frame.height, closed + 40, "It does not grow")
        picture("own 2 grown")
        // Gone back at once
        text.typeText(" End")
        back()
        tap("Instructions")
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(words(text).contains(" End"), "The last words are gone: \(words(text))")
        XCTAssertEqual(text.frame.height, closed, accuracy: 1)
        picture("own 3 closed")
        // To the questions at once: the text goes, and does not come back by itself
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        waitForKeyboard()
        text.typeText("Zebra")
        let questions = app.buttons["Use the Questions"].firstMatch
        for _ in 0..<6 where !(questions.exists && questions.isHittable) { drag(0.5, 0.25, 500) }
        questions.tap()
        let role = field("What is my role?")
        XCTAssertTrue(role.waitForExistence(timeout: 5), "The questions did not come back")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(role.exists, "The text came back by itself")
        XCTAssertFalse(tick.exists, "The tick stays")
        tap("Advanced")
        tap("Write It Myself")
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(words(text).contains("Zebra"), "The last letters are gone: \(words(text))")
    }

    /// The prompts of the app, which can be reset while something was typed
    @MainActor func testResettingAPrompt() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Models")
        tap("Prompt for Memory")
        let text = field("Prompt")
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        let usual = words(text), closed = text.frame.height
        picture("prompt 1")
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        waitForKeyboard()
        XCTAssertGreaterThan(text.frame.height, closed, "It does not open")
        text.typeText("Walrus")
        Thread.sleep(forTimeInterval: 3)
        text.typeText("Giraffe")
        app.buttons["Reset"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(words(text), usual, "It was not reset")
        tick.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(text.frame.height, closed, accuracy: 1)
    }

    @MainActor func testChangingAList() {
        start("--light", "--lists")
        openDrawer()
        tap("Film night")
        XCTAssertTrue(text("Have you watched this?").waitForExistence(timeout: 10), "There is no card")
        picture("list 1 card")
        app.buttons["Approve"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Moved “Dune”'")).firstMatch.waitForExistence(timeout: 5), "It does not say what was done")
        XCTAssertFalse(app.buttons["Stop"].exists, "The model was asked again")
        picture("list 2 approved")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        tap("Default Assistant")
        tap("Instructions")
        let list = field("What should I keep track of?")
        for _ in 0..<3 where !list.exists { app.swipeUp() }
        XCTAssertEqual(list.value as? String, "Films to watch:\nAlien\n\nWatched:\nDune\nHeat")
        picture("list 3 afterwards")
    }
}
