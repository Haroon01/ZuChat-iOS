import XCTest

final class SettingsTests: Walk {
    /// The key is checked at once, and without one the app says where to add it
    @MainActor func testOpenRouter() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("OpenRouter")
        // A row is one element, with what is at its end as a part of its name or as its value
        func row(_ name: String, _ value: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND (label CONTAINS %@ OR value CONTAINS %@)", name, value, value)).firstMatch
        }
        XCTAssertTrue(row("Status", "Works").waitForExistence(timeout: 5), "The key was not checked")
        XCTAssertTrue(row("Balance", "$12.42").waitForExistence(timeout: 5), "There is no balance")
        XCTAssertLessThan(row("Status", "Works").frame.height, 70, "The row is too tall")
        picture("openrouter 1 key")
        tap("Remove Key")
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(row("Status", "").waitForNonExistence(timeout: 5))
        let field = app.secureTextFields["API Key"]
        field.tap()
        field.typeText("wrong")
        XCTAssertTrue(row("Status", "Not Accepted").waitForExistence(timeout: 5), "A wrong key is not noticed")
        picture("openrouter 2 wrong key")
        tap("Remove Key")
        app.alerts.buttons["Remove"].tap()
        back()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Add a key'")).firstMatch.waitForExistence(timeout: 5), "Nothing says that the key is missing")
        picture("openrouter 3 no key")
    }

    @MainActor func testAssistants() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        picture("assistant 1 list")
        tap("Default Assistant")
        picture("assistant 2 page")
        app.swipeUp()
        picture("assistant 2 page end")
        for name in ["Advanced", "Instructions", "Tools"] {
            // The list only looks for rows further down
            if name == "Instructions" { app.swipeDown() }
            tap(name)
            picture("assistant 3 \(name)")
            XCTAssertFalse(app.searchFields.allElementsBoundByIndex.contains { $0.isHittable }, "A search field stayed behind")
            app.swipeUp()
            picture("assistant 3 \(name) end")
            back()
        }
        tap("Memory")
        picture("assistant 4 memory")
        tap("Cooking")
        picture("assistant 5 memory file")
        tap("Edit")
        picture("assistant 6 memory editor")
    }

    /// The number of tokens chosen here is the limit in the chat, and an assistant can have its own
    @MainActor func testContextWindow() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Chats")
        let slider = app.sliders["Context Window"]
        for _ in 0..<4 where !(slider.exists && slider.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue((slider.value as? String)?.hasPrefix("Max (") == true, "It does not start with Max: \(slider.value ?? "")")
        picture("context 1 max")
        slider.adjust(toNormalizedSliderPosition: 0)
        XCTAssertEqual(slider.value as? String, "500")
        picture("context 2 least")
        back()
        back()
        tap("Everything Markdown can do")
        func limit(_ text: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS 'Context ' AND label ENDSWITH %@ OR label CONTAINS %@", " of \(text)", " of \(text),")).firstMatch }
        XCTAssertTrue(limit("500").waitForExistence(timeout: 5), "The chat does not show the limit")
        picture("context 3 chat")
        app.navigationBars.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Default Assistant'")).firstMatch.tap()
        let own = app.switches["Context Window"]
        for _ in 0..<4 where !(own.exists && own.isHittable) { app.swipeUp(velocity: .slow) }
        own.switches.firstMatch.tap()
        let tokens = app.sliders["Tokens"]
        XCTAssertTrue(tokens.waitForExistence(timeout: 5), "There is no slider")
        XCTAssertEqual(tokens.value as? String, "500", "It does not begin with the usual one")
        tokens.adjust(toNormalizedSliderPosition: 1)
        XCTAssertTrue((tokens.value as? String)?.hasPrefix("Max") == true)
        picture("context 4 assistant")
        back()
        XCTAssertTrue(limit("500").waitForNonExistence(timeout: 5), "The one of the assistant does not count")
        picture("context 5 chat")
    }

    /// Apple's model is offered for titles alone, and nothing else changes with it
    @MainActor func testAppleTitles() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Models")
        XCTAssertFalse(app.staticTexts["Apple Intelligence"].exists)
        tap("Titles")
        XCTAssertTrue(app.staticTexts["Select Model"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Apple Intelligence'")).firstMatch.waitForExistence(timeout: 5), "Apple's model is not offered")
        picture("titles 1 models")
        let title = app.staticTexts["Select Model"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        title.press(forDuration: 0.05, thenDragTo: title.withOffset(CGVector(dx: 0, dy: 700)), withVelocity: 1500, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["Select Model"].waitForNonExistence(timeout: 5))
        tap("Memory")
        XCTAssertTrue(app.staticTexts["Select Model"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Apple Intelligence'")).firstMatch.exists, "Apple's model is offered for more than titles")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Same as Above'")).firstMatch.exists)
        picture("titles 2 memory")
    }
}
