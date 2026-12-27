import XCTest

/// Walks through the app with made-up data and takes a picture of every page
final class WalkTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = true }

    @MainActor private func start(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["--demo"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["Conversation list"].waitForExistence(timeout: 30))
    }

    @MainActor private func picture(_ name: String) {
        // Lets animations and pictures finish
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor private func tap(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ","))
        let element = named.firstMatch
        guard element.waitForExistence(timeout: 8) else {
            picture("missing \(name)")
            return XCTFail("\(name) is not on screen", file: file, line: line)
        }
        var tries = 0
        while !element.isHittable, tries < 6 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        element.tap()
    }

    @MainActor private func back() { app.navigationBars.buttons.firstMatch.tap() }

    @MainActor private func openDrawer() {
        let button = app.buttons["Conversation list"]
        if button.waitForExistence(timeout: 5), button.isHittable { button.tap() }
        XCTAssertTrue(app.buttons["Statistics"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
    }

    @MainActor private func chats(_ mode: String) {
        start(mode)
        picture("\(mode) 01 new chat")
        openDrawer()
        picture("\(mode) 02 drawer")
        tap("Everything Markdown can do")
        picture("\(mode) 03 markdown end")
        app.swipeDown()
        picture("\(mode) 04 markdown middle")
        app.swipeDown()
        app.swipeDown()
        picture("\(mode) 05 markdown start")
        for (index, title) in ["Rainfall chart", "Choosing a laptop", "Photo of a flag"].enumerated() {
            openDrawer()
            tap(title)
            picture("\(mode) 0\(index + 6) \(title)")
        }
    }

    @MainActor func testChatsInLight() { chats("--light") }
    @MainActor func testChatsInDark() { chats("--dark") }

    @MainActor func testSendingAndTheMessageMenu() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Hello there")
        picture("send 1 typed")
        tap("Send")
        Thread.sleep(forTimeInterval: 1)
        picture("send 2 writing")
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        picture("send 3 done")
        app.buttons.matching(identifier: "More options").allElementsBoundByIndex.last { $0.isHittable && $0.frame.minY > 150 && $0.frame.maxX < 200 }?.tap()
        picture("send 4 message menu")
        tap("Create a fork")
        picture("send 5 fork")
        openDrawer()
        picture("send 6 drawer with the fork")
        // A swipe closes the drawer and opens it again
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
        app.swipeRight()
        Thread.sleep(forTimeInterval: 1)
        picture("send 7 drawer by swipe")
    }

    @MainActor func testSheets() {
        start("--light")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch.tap()
        picture("sheet 1 models")
        tap("Close")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reasoning'")).firstMatch.tap()
        picture("sheet 2 reasoning")
        app.swipeDown(velocity: .fast)
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1)
        app.buttons.matching(identifier: "More options").allElementsBoundByIndex.last { $0.isHittable && $0.frame.maxX > 250 && $0.frame.minY > 400 }?.tap()
        picture("sheet 3 plus")
        tap("Compress History")
        picture("sheet 4 compress")
    }

    @MainActor func testAFailedRequest() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("fail please")
        tap("Send")
        XCTAssertTrue(app.staticTexts["The demo was asked to fail"].waitForExistence(timeout: 20))
        picture("failure")
    }

    @MainActor private func pages(_ mode: String) {
        start(mode)
        openDrawer()
        tap("Chat History")
        picture("\(mode) page history")
        back()
        tap("Search Chats")
        app.typeText("salt")
        picture("\(mode) page search")
        tap("Close")
        back()
        tap("Statistics")
        picture("\(mode) page statistics")
        app.swipeUp()
        picture("\(mode) page statistics end")
        back()
        tap("Settings")
        picture("\(mode) page settings")
        tap("Preferences")
        picture("\(mode) page preferences")
        for name in ["Theme", "Notifications", "General", "UI Preferences"] {
            tap(name)
            picture("\(mode) page \(name)")
            app.swipeUp()
            picture("\(mode) page \(name) end")
            back()
        }
        back()
        for name in ["Default Model and Prompt", "Data Backup", "Storage Management", "About"] {
            tap(name)
            picture("\(mode) page \(name)")
            back()
        }
    }

    @MainActor func testPagesInLight() { pages("--light") }
    @MainActor func testPagesInDark() { pages("--dark") }

    @MainActor func testProviders() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Providers")
        picture("provider 1 list")
        tap("OpenRouter")
        picture("provider 2 configuration")
        tap("Models")
        picture("provider 3 models")
        tap("Avaliable Models")
        picture("provider 4 available")
        tap("Close")
        tap("Add New Model")
        picture("provider 5 new model")
    }

    @MainActor func testAssistants() {
        start("--light")
        openDrawer()
        tap("Assistant Settings")
        picture("assistant 1 list")
        tap("Default Assistant")
        picture("assistant 2 page")
        for name in ["Basic Settings", "Prompts", "Local Tools"] {
            tap(name)
            picture("assistant 3 \(name)")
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
