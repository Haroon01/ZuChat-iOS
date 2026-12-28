import XCTest

/// Starts the app with made-up data and takes pictures of its pages
class Walk: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws { continueAfterFailure = true }

    @MainActor func start(_ arguments: String...) {
        app = XCUIApplication()
        app.launchArguments = ["--demo"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["Conversation list"].waitForExistence(timeout: 30))
    }

    @MainActor func picture(_ name: String) {
        // Lets animations and pictures finish
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor func tap(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ","))
        guard named.firstMatch.waitForExistence(timeout: 8) else {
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

    @MainActor func back() { app.navigationBars.buttons.firstMatch.tap() }

    @MainActor func openDrawer() {
        let button = app.buttons["Conversation list"]
        if button.waitForExistence(timeout: 5), button.isHittable { button.tap() }
        XCTAssertTrue(app.buttons["Statistics"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
    }
}
