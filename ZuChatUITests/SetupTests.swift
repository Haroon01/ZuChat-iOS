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
        let sonnet = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Claude Sonnet'")).firstMatch
        if sonnet.waitForExistence(timeout: 5) { sonnet.tap() }
        XCTAssertTrue(app.staticTexts["Select Model"].waitForNonExistence(timeout: 5), "No model was chosen")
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
