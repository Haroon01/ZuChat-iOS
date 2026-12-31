import UIKit
import XCTest

/// Temporary chats, and the emoji of a picture
final class GhostTests: Walk {
    @MainActor private func send(_ text: String) {
        let box = app.textViews["message"]
        box.tap()
        box.typeText(text)
        tap("Send")
    }

    @MainActor private func closeDrawer() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
    }

    /// Never in the list, there until it is closed, and gone after that
    @MainActor func testATemporaryChat() {
        XCTAssertNil(UIImage(systemName: "ghost"), "iOS has a ghost of its own now")
        start("--light")
        app.buttons["Temporary Chat"].tap()
        XCTAssertTrue(app.buttons["Save Chat"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Temporary Chat"].exists)
        picture("ghost 1 empty")
        send("Nothing to see here")
        waitForReply()
        picture("ghost 2 after a reply")
        XCTAssertFalse(app.staticTexts["Temporary Chat"].exists)
        app.staticTexts.allElementsBoundByIndex.last { $0.isHittable && $0.frame.minY > 150 && $0.frame.maxY < 600 && $0.frame.height > 15 }?.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Create a fork"].exists)
        picture("ghost 3 menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.97)).tap()
        Thread.sleep(forTimeInterval: 1)
        openDrawer()
        picture("ghost 4 drawer")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Demo title'")).firstMatch.exists)
        closeDrawer()
        let reply = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'a made-up reply'")).firstMatch
        XCTAssertTrue(reply.exists && app.buttons["Save Chat"].isHittable, "The chat was closed with the drawer")
        app.buttons["New conversation"].tap()
        XCTAssertTrue(app.staticTexts["New chat"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Temporary Chat"].exists && !reply.exists)
        openDrawer()
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Demo title' OR label CONTAINS 'Nothing to see'")).firstMatch.exists)
    }

    /// For a video: how the ghost looks at what is typed, flies off, and leaves with the chat
    @MainActor func testTheGhost() {
        start("--light")
        app.buttons["Temporary Chat"].tap()
        XCTAssertTrue(app.staticTexts["Temporary Chat"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 9)
        picture("ghost 8 bored")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Where are my keys")
        picture("ghost 9 watching")
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        box.typeText("the keys!")
        Thread.sleep(forTimeInterval: 2)
        tap("Send")
        XCTAssertTrue(app.staticTexts["Temporary Chat"].waitForNonExistence(timeout: 5), "The ghost stayed")
        waitForReply()
        app.buttons["New conversation"].tap()
        XCTAssertTrue(app.staticTexts["New chat"].waitForExistence(timeout: 5))
        // The new chat can be used at once
        box.tap()
        box.typeText("Next")
        XCTAssertEqual(box.value as? String, "Next")
        app.buttons["Temporary Chat"].tap()
        XCTAssertTrue(app.staticTexts["Temporary Chat"].waitForExistence(timeout: 5))
        app.buttons["New conversation"].tap()
        XCTAssertTrue(app.staticTexts["New chat"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 2)
        picture("ghost 10 gone")
    }

    /// Kept while its reply is written, with everything in it
    @MainActor func testSavingATemporaryChat() {
        start("--dark")
        // A wrong tap is taken back at the same place, and what was typed stays
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Keep this")
        app.buttons["Temporary Chat"].tap()
        XCTAssertTrue(app.buttons["Save Chat"].waitForExistence(timeout: 5))
        XCTAssertEqual(box.value as? String, "Keep this")
        app.buttons["Save Chat"].tap()
        XCTAssertTrue(app.staticTexts["New chat"].waitForExistence(timeout: 5))
        XCTAssertEqual(box.value as? String, "Keep this")
        app.buttons["Temporary Chat"].tap()
        XCTAssertTrue(app.buttons["Save Chat"].waitForExistence(timeout: 5))
        picture("ghost 5 with a draft")
        tap("Send")
        app.buttons["Save Chat"].tap()
        XCTAssertTrue(app.buttons["Temporary Chat"].waitForExistence(timeout: 5))
        picture("ghost 6 saved")
        waitForReply()
        Thread.sleep(forTimeInterval: 3)
        app.terminate()
        start("--dark", "--keep")
        openDrawer()
        picture("ghost 7 drawer after saving")
        tap("Demo title")
        XCTAssertTrue(app.staticTexts["This is line 12 of a made-up reply that arrives one word at a time."].waitForExistence(timeout: 5))
        picture("ghost 8 after a restart")
    }

    @MainActor func testChoosingAnEmoji() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        tap("Default Assistant")
        tap("Change avatar")
        tap("Choose Emoji")
        let chosen = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Emoji' AND value != nil AND value != ''")).firstMatch
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20), "There is no keyboard")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        picture("emoji 1 keyboard")
        XCTAssertFalse(app.keyboards.keys["q"].exists || app.keyboards.keys["Q"].exists, "This is not the emoji keyboard")
        app.keyboards.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4)).tap()
        Thread.sleep(forTimeInterval: 1)
        picture("emoji 2 chosen")
        let first = chosen.value as? String
        XCTAssertTrue(first?.isEmpty == false && first != "None", "Nothing was chosen")
        app.keyboards.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.55)).tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertNotEqual(chosen.value as? String, first, "The second one did not replace the first")
        let second = chosen.value as? String
        app.buttons["Save"].tap()
        Thread.sleep(forTimeInterval: 1)
        picture("emoji 3 saved")
        // Cancel leaves it as it was
        tap("Change avatar")
        tap("Choose Emoji")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
        XCTAssertEqual(chosen.value as? String, second)
        app.buttons["Cancel"].tap()
    }
}
