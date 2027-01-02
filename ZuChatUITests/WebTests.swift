import XCTest

/// Web pages open in a sheet of the app. What is on them does not matter, and they can stay empty without a connection.
final class WebTests: Walk {
    private var steps: [String] { ((try? String(contentsOf: Self.out.appending(path: "web.txt"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

    private var opened: [String] { steps.filter { $0.hasPrefix("opens ") }.map { String($0.dropFirst(6)) } }

    @MainActor private var done: XCUIElement { app.buttons.matching(NSPredicate(format: "label == 'Done' OR label == 'Close'")).firstMatch }

    /// Opens a page, and closes it again with its button or a finger
    @MainActor private func visit(_ address: String, pulls: Bool = false, line: UInt = #line, by open: () -> Void) {
        let before = opened.count, balances = steps.filter { $0 == "balance" }.count
        open()
        XCTAssertTrue(done.waitForExistence(timeout: 20), "\(address) has no button to close it", line: line)
        XCTAssertEqual(Array(opened.dropFirst(before)), [address], line: line)
        XCTAssertEqual(app.state, .runningForeground, "\(address) left the app", line: line)
        picture("web \(address.replacing("/", with: " "))")
        if pulls {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.085)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)), withVelocity: .fast, thenHoldForDuration: 0)
        } else { done.tap() }
        XCTAssertTrue(done.waitForNonExistence(timeout: 10), "\(address) did not close", line: line)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(steps.filter { $0 == "closes" }.count, opened.count, "Closing \(address) went unnoticed", line: line)
        XCTAssertGreaterThan(steps.filter { $0 == "balance" }.count, balances, "The balance was not read again", line: line)
    }

    @MainActor func testPagesOfTheSettings() {
        forget("web.txt")
        start("--light", "--broke")
        visit("https://openrouter.ai/settings/credits") { tap("Add Credits") }
        XCTAssertTrue(app.buttons["Add Credits"].isHittable, "It is not back at the chat")
        openDrawer()
        tap("Settings")
        tap("OpenRouter")
        visit("https://openrouter.ai/settings/keys", pulls: true) { tap("Manage Keys") }
        visit("https://openrouter.ai/settings/credits") { tap("Credit") }
        XCTAssertTrue(app.navigationBars["OpenRouter"].isHittable)
        back()
        tap("About")
        visit("https://github.com/Haroon01/ZuChat-iOS") { tap("GitHub") }
        visit("https://github.com/Haroon01/ZuChat-iOS/blob/master/LICENSE") { tap("Licence") }
        XCTAssertTrue(app.navigationBars["About"].isHittable)
    }

    @MainActor func testTheKeyAtTheFirstOpen() {
        forget("web.txt")
        launch(["--fresh", "--light"])
        XCTAssertTrue(app.buttons["Get Started"].waitForExistence(timeout: 30))
        tap("Get Started")
        visit("https://openrouter.ai/settings/keys") { tap("Get a key") }
        XCTAssertTrue(app.secureTextFields["API Key"].isHittable)
    }

    /// In a message, in the list of its sources, and where its text is selected
    @MainActor func testLinksInAChat() {
        forget("web.txt")
        start("--dark", "--links")
        openDrawer()
        tap("A reply with sources")
        Thread.sleep(forTimeInterval: 2)
        let link = app.links["this page"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), "There is no link")
        visit("https://example.com/bread") { link.tap() }
        tap("2 Citations")
        visit("https://example.com/flour") { tap("2. Flour") }
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'The words'")).firstMatch.press(forDuration: 1)
        tap("Select and Copy")
        Thread.sleep(forTimeInterval: 1)
        let word = app.textViews.links["this page"]
        XCTAssertTrue(word.waitForExistence(timeout: 5), "There is no link in the text to select")
        visit("https://example.com/bread") { word.tap() }
        // An address that is not one of the web is left to iOS
        let mail = app.links["a letter"]
        if mail.exists { mail.tap() }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(opened.contains { $0.hasPrefix("mailto") })
        app.activate()
    }

    /// The curtain of a private assistant lies over the page too, and it goes with the chat when Face ID says no
    @MainActor func testAPageUnderTheCurtain() {
        let face = Self.out.appending(path: "face.txt")
        try? "yes".write(to: face, atomically: true, encoding: .utf8)
        forget("web.txt")
        start("--light", "--private", "--faceless", "--impatient", "--broke", "--slowest-face")
        openDrawer()
        app.buttons["assistant"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Assistants"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Diary'")).firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hidden rainfall'")).firstMatch.waitForExistence(timeout: 20))
        // The chat beside the list
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
        tap("New conversation")
        Thread.sleep(forTimeInterval: 1)
        tap("Add Credits")
        XCTAssertTrue(done.waitForExistence(timeout: 20))
        forget("face.txt")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(locked.waitForExistence(timeout: 8), "It is still open")
        // The page is drawn by another process, so its button counts as hittable even under something
        for name in ["web.txt", "lock.txt"] { forget(name) }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: done.frame.midX, dy: done.frame.midY)).tap()
        // The page is closed below the curtain once the answer is there, which says nothing about the tap
        // Read at once, as `written` waits for a file
        let pages = steps, answer = try? String(contentsOf: Self.out.appending(path: "lock.txt"), encoding: .utf8)
        XCTAssertFalse((answer ?? "").contains("answers"), "The tap came too late to show anything")
        XCTAssertEqual(pages, [], "A tap went through the curtain")
        XCTAssertTrue(locked.waitForNonExistence(timeout: 15))
        XCTAssertTrue(done.waitForNonExistence(timeout: 5), "The page of the private chat is still there")
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
    }
}
