import XCTest

/// Starts the app with made-up data and takes pictures of its pages
class Walk: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = true }

    @MainActor func start(_ arguments: String...) { start(arguments) }

    @MainActor func start(_ arguments: [String]) {
        launch(arguments)
        XCTAssertTrue(app.buttons["Conversation list"].waitForExistence(timeout: 30))
    }

    @MainActor func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["--demo"] + arguments
        app.launchEnvironment["ZUCHAT_OUT"] = Self.out.path
        app.launchEnvironment["ZUCHAT_ANDROID"] = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Core/Tests/ZuChatCoreTests/Fixtures/android.db").path
        app.launch()
    }

    /// The app writes what a picture cannot show here
    static let out = FileManager.default.temporaryDirectory

    /// Waits for a file from the app
    func written(_ name: String) -> String? {
        let url = Self.out.appending(path: name)
        for _ in 0..<40 {
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return nil
    }

    func forget(_ name: String) { try? FileManager.default.removeItem(at: Self.out.appending(path: name)) }

    @MainActor func picture(_ name: String) {
        // Lets animations and pictures finish
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The screen with the padlock
    @MainActor var locked: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Locked'")).firstMatch }

    @MainActor func tap(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ","))
        // Lists only make the rows near the screen
        for _ in 0..<4 where !named.firstMatch.waitForExistence(timeout: 3) { app.swipeUp(velocity: .slow) }
        guard named.firstMatch.waitForExistence(timeout: 3) else {
            picture("missing \(name)")
            return XCTFail("\(name) is not on screen", file: file, line: line)
        }
        // Pages below the open one can have the same words
        for _ in 0..<6 {
            if let element = named.allElementsBoundByIndex.first(where: \.isHittable) { return element.tap() }
            app.swipeUp(velocity: .slow)
        }
        picture("unreachable \(name)")
        XCTFail("\(name) cannot be tapped", file: file, line: line)
    }

    @MainActor func waitForReply() {
        // On a slow simulator it can be over by now
        _ = app.buttons["Stop"].waitForExistence(timeout: 2)
        XCTAssertTrue(app.buttons["Stop"].waitForNonExistence(timeout: 30), "The reply did not end")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'a made-up reply'")).firstMatch.exists, "There is no reply")
    }

    @MainActor func back() { app.navigationBars.buttons["BackButton"].firstMatch.tap() }

    @MainActor func openDrawer() {
        let button = app.buttons["Conversation list"]
        if button.waitForExistence(timeout: 5), button.isHittable { button.tap() }
        XCTAssertTrue(app.buttons["Statistics"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
    }
}
