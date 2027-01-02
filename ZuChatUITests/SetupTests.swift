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

    @MainActor private func openOwnText(_ arguments: String...) -> XCUIElement {
        start(["--light"] + arguments)
        openDrawer()
        tap("Settings")
        tap("Assistants")
        tap("Cook")
        tap("Instructions")
        let text = app.textViews["Instructions"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5), "There is no field for the text")
        return text
    }

    /// The row with the names, which has to follow right below the text
    @MainActor private func gap(below text: XCUIElement) -> Double { app.staticTexts["Tap to insert:"].firstMatch.frame.minY - text.frame.maxY }

    /// Above the keyboard, which a swipe over the whole screen would touch
    @MainActor private func scroll(_ speed: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
    }

    /// 3,000 words: a fixed height until someone types in it, then all of it, and no letter takes long
    @MainActor func testLongInstructions() {
        let text = openOwnText("--long-prompt"), window = app.windows.firstMatch.frame
        Thread.sleep(forTimeInterval: 1)
        picture("long 1 closed")
        let closed = text.frame
        XCTAssertTrue(closed.height > 120 && closed.height < 260, "It has no fixed height: \(closed.height)")
        XCTAssertLessThan(abs(gap(below: text)), 50, "There is a blank space below it")
        XCTAssertFalse(app.buttons["Full screen"].exists)

        // Opens where it is, with the cursor where it was tapped
        forget("letters.txt")
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1.5)
        picture("long 2 open")
        let open = text.frame
        XCTAssertGreaterThan(open.height, 4000, "It does not show all of its text")
        XCTAssertEqual(open.minY, closed.minY, accuracy: 3, "Its first line moved")
        let began = Date.now
        text.typeText("Quick brown foxes jump over lazy dogs")
        print("LONG typing took \(Date.now.timeIntervalSince(began)) s")
        let times = (written("letters.txt") ?? "").split(separator: "\n").compactMap { Double($0) }.sorted()
        print("LONG letters in ms: \(times)")
        XCTAssertGreaterThan(times.count, 20, "No letters were measured")
        XCTAssertLessThan(times.isEmpty ? 999 : times[times.count / 2], 25, "A letter takes long")
        XCTAssertTrue((text.value as? String ?? "").contains("Quick brown foxes jump over lazy dogs"))

        // A new line makes it one line higher
        let before = text.frame.height
        text.typeText("\n")
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertTrue((15...30).contains(text.frame.height - before), "A line made it \(text.frame.height - before) higher")
        picture("long 3 typed")

        // All the way down: the text ends where the row ends
        let last = app.staticTexts["Tap to insert:"].firstMatch
        for _ in 0..<40 where !(last.exists && last.frame.maxY < window.height * 0.55) { scroll(last.exists ? 300 : 3000) }
        Thread.sleep(forTimeInterval: 1)
        picture("long 4 end")
        XCTAssertLessThan(abs(gap(below: text)), 50, "There is a blank space below the text")
        // The cursor at the end stays over the keyboard while lines are added
        if !app.keyboards.firstMatch.exists { print("LONG the keyboard went while scrolling") }
        let end = text.frame.maxY
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.midX, dy: end - 8)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        for i in 1...8 { text.typeText("\nLine \(i)") }
        Thread.sleep(forTimeInterval: 1)
        picture("long 5 typed at the end")
        let keyboard = app.keyboards.firstMatch.frame
        XCTAssertLessThan(text.frame.maxY, keyboard.minY + 2, "The cursor is behind the keyboard")
        XCTAssertGreaterThan(text.frame.maxY, 200, "The cursor is above the screen")
        XCTAssertTrue((text.value as? String ?? "").hasSuffix("The last line.\nLine 1\nLine 2\nLine 3\nLine 4\nLine 5\nLine 6\nLine 7\nLine 8"), "It was typed somewhere else")

        // Closed, it is as before, and its beginning can be seen
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: window.midX, dy: keyboard.minY - 60))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)), withVelocity: 500, thenHoldForDuration: 0.1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard stays")
        Thread.sleep(forTimeInterval: 1.5)
        picture("long 6 closed again")
        XCTAssertEqual(text.frame.height, closed.height, accuracy: 1)
        XCTAssertTrue(text.frame.minY > 40 && text.frame.maxY < window.height, "The field is off the screen: \(text.frame)")
        XCTAssertLessThan(abs(gap(below: text)), 50, "There is a blank space below it")

        // Nothing is lost
        back()
        tap("Instructions")
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        let kept = text.value as? String ?? ""
        XCTAssertTrue(kept.contains("Quick brown foxes") && kept.hasSuffix("Line 8"), "What was typed is gone")
    }

    /// A short text: the height stays until there are more lines than fit, and the names go in where the cursor is
    @MainActor func testShortInstructions() {
        let text = openOwnText()
        let closed = text.frame.height
        picture("own 1 short")
        // Without the cursor they go to the end
        tap("Date: {{cur_date}}")
        XCTAssertTrue((text.value as? String ?? "").hasSuffix("UK ingredients.{{cur_date}}"), "It is not at the end: \(text.value ?? "")")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        // Below the text, which puts the cursor at its end
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(text.frame.height, closed, accuracy: 1, "A short text made it higher")
        text.typeText(" one")
        tap("Date: {{cur_date}}")
        text.typeText("two")
        XCTAssertTrue((text.value as? String ?? "").hasSuffix("{{cur_date}} one{{cur_date}}two"), "It is not where the cursor was: \(text.value ?? "")")
        text.typeText(String(repeating: "\nMore", count: 10))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(text.frame.height, closed + 40, "It does not grow")
        picture("own 2 grown")
        // The tick closes the keyboard, and goes with it
        let done = app.navigationBars.buttons["Done"].firstMatch
        XCTAssertTrue(done.exists, "There is no tick")
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "The keyboard stays")
        XCTAssertTrue(done.waitForNonExistence(timeout: 3), "The tick stays")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(text.frame.height, closed, accuracy: 1)
        picture("own 3 closed")
        // Leaving in the middle of typing. A cut off text opens at the place that was tapped, which is a line of its own here.
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 1)
        text.typeText(" End")
        back()
        tap("Instructions")
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue((text.value as? String ?? "").contains("More End\n"), "The last words are gone: \(text.value ?? "")")
        XCTAssertEqual(text.frame.height, closed, accuracy: 1)
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        text.typeText("Z")
        let questions = app.buttons["Use the Questions"].firstMatch
        for _ in 0..<5 where !(questions.exists && questions.isHittable) { scroll(300) }
        tap("Use the Questions")
        XCTAssertTrue(field("What is my role?").waitForExistence(timeout: 5), "The questions did not come back")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(field("What is my role?").exists, "The text came back by itself")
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
