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

    /// Over the message box, until it is closed or the amount in the settings is lower
    @MainActor func testLowCredit() {
        start("--light", "--broke")
        let left = app.staticTexts["$0.62 left"], line = app.staticTexts["AI can make mistakes · $0.62 left"]
        XCTAssertTrue(left.waitForExistence(timeout: 10), "There is no warning")
        XCTAssertTrue(line.exists, "The line under the box does not say what is left")
        XCTAssertTrue(app.buttons["Add Credits"].exists)
        XCTAssertGreaterThan(line.frame.minY, app.textViews["message"].frame.maxY)
        picture("credit 1 low")
        app.buttons["Dismiss"].tap()
        XCTAssertTrue(left.waitForNonExistence(timeout: 3), "The warning stayed")
        // Not in a chat that was there before, but in a new one
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(left.exists, "It came back at once")
        app.swipeDown(velocity: .slow)
        picture("credit 2 line over a chat")
        tap("New conversation")
        XCTAssertTrue(left.waitForExistence(timeout: 3), "A new chat has no warning")
        openDrawer()
        tap("Settings")
        tap("OpenRouter")
        app.swipeUp()
        picture("credit 3 settings")
        app.switches["Low Credit Warning"].switches.firstMatch.tap()
        back()
        back()
        // The list is still open over the chat
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(left.exists, "It is turned off")
        XCTAssertTrue(line.exists)
    }

    /// Not every key may read the balance
    @MainActor func testSecretBalance() {
        start("--light", "--secretive")
        XCTAssertTrue(app.staticTexts["AI can make mistakes"].waitForExistence(timeout: 10))
        openDrawer()
        tap("Settings")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Unavailable' OR value CONTAINS 'Unavailable'")).firstMatch.waitForExistence(timeout: 5))
        tap("OpenRouter")
        Thread.sleep(forTimeInterval: 1)
        picture("credit 4 unavailable")
        XCTAssertFalse(app.switches["Low Credit Warning"].firstMatch.isEnabled)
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

    /// One setting for all, and one for each assistant that says what the first one is
    @MainActor func testPromptCaching() {
        start("--dark", "--grey")
        openDrawer()
        tap("Settings")
        func caching(_ value: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Prompt Caching' AND (label ENDSWITH %@ OR value == %@)", value, value)).firstMatch }
        func says(_ text: String) -> Bool { app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.waitForExistence(timeout: 3) }
        func choose(_ title: String) {
            let item = app.buttons[title]
            XCTAssertTrue(item.waitForExistence(timeout: 3), "\(title) is not in the menu")
            item.tap()
        }
        XCTAssertTrue(caching("5 minutes").waitForExistence(timeout: 5), "It does not start with 5 minutes: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        XCTAssertTrue(says("Makes longer chats cheaper"))
        picture("caching 1 settings")
        caching("5 minutes").tap()
        XCTAssertFalse(app.buttons["Default (5 minutes)"].exists)
        picture("caching 2 menu")
        choose("1 hour")
        XCTAssertTrue(caching("1 hour").waitForExistence(timeout: 3))
        tap("Assistants")
        tap("Default Assistant")
        let own = caching("Default")
        for _ in 0..<4 where !(own.exists && own.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(own.exists)
        XCTAssertTrue(says("now 1 hour."))
        picture("caching 3 assistant")
        own.tap()
        XCTAssertTrue(app.buttons["Default (1 hour)"].waitForExistence(timeout: 3))
        picture("caching 4 menu of an assistant")
        choose("Off")
        XCTAssertTrue(caching("Off").waitForExistence(timeout: 3))
        back()
        back()
        XCTAssertTrue(caching("1 hour").waitForExistence(timeout: 3), "The assistant changed the settings")
    }

    /// Apple's model is offered for titles alone, with a switch, and nothing else changes with it
    @MainActor func testAppleTitles() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Models")
        let apple = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Use Apple Intelligence'")).firstMatch
        XCTAssertTrue(apple.waitForExistence(timeout: 5), "There is no switch for Apple's model")
        picture("titles 1 models")
        for (row, first) in [("Title Model", nil), ("Memory", "Same as Titles")] as [(String, String?)] {
            tap(row)
            let title = app.staticTexts["Select Model"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Apple Intelligence'")).firstMatch.exists, "Apple's model is in the list for \(row)")
            if let first { XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", first)).firstMatch.exists) }
            picture("titles 2 \(row)")
            let top = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 700)), withVelocity: 1500, thenHoldForDuration: 0)
            XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        }
        // Not every simulator has it
        guard apple.isEnabled else { return }
        apple.switches.firstMatch.tap()
        XCTAssertTrue(app.buttons["Prompt for Titles"].waitForNonExistence(timeout: 5), "Apple's model has no use for the prompt")
        picture("titles 3 apple")
    }
}
