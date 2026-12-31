import XCTest

/// Private assistants. Face ID always says yes here, or with --faceless only while a file is there.
final class PrivateTests: Walk {
    private static let face = "face.txt"
    private func showFace() { try? "yes".write(to: Self.out.appending(path: Self.face), atomically: true, encoding: .utf8) }

    @MainActor private func pick(_ name: String) {
        app.buttons["assistant"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Assistants"].waitForExistence(timeout: 5), "The sheet did not open")
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", name)).firstMatch.tap()
    }

    /// Looks for "rainfall" in the chats of all assistants
    @MainActor private func searchEverywhere() {
        app.textFields["search"].tap()
        // With the keyboard closed again, as the buttons at the bottom lie under it
        app.typeText("rainfall\n")
        Thread.sleep(forTimeInterval: 1)
        app.buttons["All Assistants"].tap()
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor private func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }

    @MainActor func testOpeningAPrivateAssistant() {
        start("--light", "--private")
        openDrawer()
        searchEverywhere()
        XCTAssertTrue(row("Rainfall chart").exists)
        XCTAssertFalse(row("Hidden rainfall").exists, "A search of all assistants found a private chat")
        tap("Clear")
        app.buttons["assistant"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Assistants"].waitForExistence(timeout: 5))
        picture("private 1 padlock in the sheet")
        app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Diary'")).firstMatch.tap()
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 6), "It did not open")
        picture("private 2 open")
        forget("copied.txt")
        tap("Hidden rainfall")
        let message = app.staticTexts["Nobody will hear of it."]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        message.press(forDuration: 1)
        tap("Copy")
        XCTAssertEqual(written("copied.txt"), "here", "The copied text goes to other devices")
        picture("private 3 chat")

        // Not on this one after a restart
        app.terminate()
        start("--light", "--private", "--keep")
        openDrawer()
        XCTAssertFalse(app.buttons["assistant"].firstMatch.label.hasSuffix("Diary"), "It started on a private assistant")
        XCTAssertFalse(row("Hidden rainfall").exists)
        XCTAssertFalse(app.buttons["Unlock"].exists)
    }

    @MainActor func testWithoutAFace() {
        forget(Self.face)
        start("--dark", "--private", "--faceless")
        openDrawer()
        pick("Diary")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.navigationBars["Assistants"].exists, "It opened without a face")
        app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Diary'")).firstMatch.press(forDuration: 1)
        tap("Assistant Settings")
        let unlock = app.buttons["Unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5), "Its settings are not locked")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.staticTexts["Instructions"].exists)
        picture("private 4 locked settings")
        showFace()
        unlock.tap()
        XCTAssertTrue(app.staticTexts["Instructions"].waitForExistence(timeout: 5), "Its settings did not open")
        back()
        Thread.sleep(forTimeInterval: 1.5)
        forget(Self.face)
        // Open is open, until the app was left
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 5))
    }

    /// Left for too long, it is locked again, and another assistant can still be used
    @MainActor func testLeavingAPrivateAssistant() {
        showFace()
        start("--light", "--private", "--faceless", "--impatient")
        openDrawer()
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 6))
        tap("Hidden rainfall")
        XCTAssertTrue(app.staticTexts["Nobody will hear of it."].waitForExistence(timeout: 5))
        forget(Self.face)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        let unlock = app.buttons["Unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 6), "It is still open")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.buttons["Conversation list"].isHittable, "The chat can be used")
        picture("private 5 locked after a while")
        showFace()
        unlock.tap()
        XCTAssertTrue(unlock.waitForNonExistence(timeout: 5), "It did not open")
        XCTAssertTrue(app.staticTexts["Nobody will hear of it."].exists, "The chat is gone")

        forget(Self.face)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        let other = app.buttons["Use Another Assistant"]
        XCTAssertTrue(other.waitForExistence(timeout: 6))
        Thread.sleep(forTimeInterval: 1.5)
        other.tap()
        XCTAssertTrue(other.waitForNonExistence(timeout: 5))
        openDrawer()
        XCTAssertFalse(app.buttons["assistant"].firstMatch.label.hasSuffix("Diary"))
        XCTAssertTrue(app.buttons["Rainfall chart"].waitForExistence(timeout: 5))
    }

    @MainActor func testMakingAnAssistantPrivate() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Cook'")).firstMatch.tap()
        tap("Memory")
        app.switches["Share with All Assistants"].switches.firstMatch.tap()
        app.navigationBars["Memory"].buttons.firstMatch.tap()
        let toggle = app.switches["Private"].switches.firstMatch
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp(velocity: .slow) }
        toggle.tap()
        let note = app.alerts.firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "Nothing says that the shared memories stay")
        picture("private 6 memory starts empty")
        note.buttons["OK"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete Chats'")).firstMatch.tap()
        tap("After 1 Hour")
        // Its only chat is older than that
        let sure = app.buttons["Delete"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 5), "It deletes chats without a question")
        picture("private 7 deleting older chats")
        sure.tap()
        Thread.sleep(forTimeInterval: 1)
        picture("private 8 settings")
        // The assistant, all of them, and the settings
        for _ in 0..<3 {
            back()
            Thread.sleep(forTimeInterval: 1)
        }
        openDrawer()
        pick("Cook")
        XCTAssertTrue(app.staticTexts["No Chats"].waitForExistence(timeout: 5), "The older chat is still there")
    }

    /// Old chats are gone at the start. The setting for the first assistant does not offer the private one.
    @MainActor func testTheAssistantAtTheStart() {
        start("--dark", "--private", "--fading")
        openDrawer()
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 6))
        XCTAssertFalse(row("Long ago").exists, "A chat is older than it may be")
        tap("Settings")
        tap("Chats")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open With'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Cook"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Diary"].exists)
        picture("private 9 first assistant")
        app.buttons["Cook"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        app.terminate()
        start("--dark", "--private", "--fading", "--keep")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Cook' OR label CONTAINS 'Cook,'")).firstMatch.waitForExistence(timeout: 5), "It did not start on the one that was chosen")
    }
}
