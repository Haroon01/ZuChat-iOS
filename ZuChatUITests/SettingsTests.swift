import XCTest

final class SettingsTests: Walk {
    /// The key is checked at once, and without one the app says where to add it
    @MainActor func testOpenRouter() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("OpenRouter")
        XCTAssertTrue(app.staticTexts["Works"].waitForExistence(timeout: 5), "The key was not checked")
        XCTAssertTrue(app.staticTexts["$12.42"].waitForExistence(timeout: 5), "There is no balance")
        picture("openrouter 1 key")
        tap("Remove Key")
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(app.staticTexts["Status"].waitForNonExistence(timeout: 5))
        let field = app.secureTextFields["API Key"]
        field.tap()
        field.typeText("wrong")
        XCTAssertTrue(app.staticTexts["Not Accepted"].waitForExistence(timeout: 5), "A wrong key is not noticed")
        picture("openrouter 2 wrong key")
        tap("Remove Key")
        app.alerts.buttons["Remove"].tap()
        back()
        XCTAssertTrue(app.staticTexts["Add a Key"].waitForExistence(timeout: 5), "Nothing says that the key is missing")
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
        for name in ["Basic Settings", "Prompts", "Local Tools"] {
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
}
