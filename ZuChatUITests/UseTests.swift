import XCTest

/// Does what is done with a chat every day
final class UseTests: Walk {
    @MainActor func testAnsweringAQuestion() {
        start("--light")
        openDrawer()
        tap("Choosing a laptop")
        tap("Under £500")
        tap("Submit")
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5) || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'made-up reply'")).firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 5)
        picture("use 1 answered")
    }

    @MainActor func testVersionsAndEditing() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        tap("Previous branch")
        XCTAssertTrue(app.staticTexts["1/2"].waitForExistence(timeout: 5))
        picture("use 2 first version")
        tap("Show me everything you can format")
        XCTAssertTrue(app.staticTexts["Editing"].waitForExistence(timeout: 5))
        picture("use 3 editing")
        tap("Cancel Edit")
        XCTAssertFalse(app.staticTexts["Editing"].exists)
    }

    @MainActor func testFoldersAndAssistants() {
        start("--light")
        openDrawer()
        tap("Trips")
        XCTAssertTrue(app.staticTexts["Weekend in Bath"].waitForExistence(timeout: 5) || app.buttons["Weekend in Bath"].exists)
        picture("use 4 folder")
        app.buttons["Default Assistant"].firstMatch.tap()
        picture("use 5 assistants")
        tap("Cook")
        Thread.sleep(forTimeInterval: 1)
        picture("use 6 new chat with the cook")
        openDrawer()
        tap("Pancakes for four")
        picture("use 7 chat with a gradient")
    }

    @MainActor func testRestartKeepsChats() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Remember me")
        tap("Send")
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 3)
        app.terminate()
        start("--light", "--keep")
        openDrawer()
        tap("Demo title")
        XCTAssertTrue(app.staticTexts["Remember me"].waitForExistence(timeout: 5) || app.staticTexts["This is line 12 of a made-up reply that arrives one word at a time."].exists)
        picture("use 8 after a restart")
    }

    @MainActor func testSafeMode() {
        app = XCUIApplication()
        app.launchArguments = ["--safe"]
        app.launch()
        XCTAssertTrue(app.buttons["Enter App"].waitForExistence(timeout: 20))
        picture("use 9 safe mode")
        app.buttons["Enter App"].tap()
        XCTAssertTrue(app.buttons["Conversation list"].waitForExistence(timeout: 20))
    }
}
