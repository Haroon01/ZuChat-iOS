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
        XCTAssertFalse(locked.exists)
    }

    private var steps: [String] { (written("lock.txt") ?? "").split(separator: "\n").map(String.init) }

    /// In the list of the settings
    @MainActor private var listed: XCUIElement { app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS 'Diary'")).firstMatch }

    /// From the screen with the padlock until it has gone again, which needs no tap
    @MainActor private func waitForTheAnswer(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(locked.waitForExistence(timeout: 6), "There is no padlock", file: file, line: line)
        XCTAssertTrue(locked.waitForNonExistence(timeout: 10), "The padlock stays", file: file, line: line)
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// The middle of the screen
    @MainActor private func middle() -> Data? {
        let image = app.screenshot().image.cgImage!, width = image.width / 2, height = image.height / 3
        return image.cropping(to: CGRect(x: width / 2, y: height, width: width, height: height)).flatMap { UIImage(cgImage: $0).pngData() }
    }

    /// The screen with the padlock comes first, and Face ID over it. Nothing on it can be tapped or moves. Once the app is back, the screen goes.
    @MainActor func testThePadlockComesFirst() {
        start("--light", "--private", "--aside", "--slow-face")
        openDrawer()
        forget("lock.txt")
        pick("Diary")
        XCTAssertTrue(locked.waitForExistence(timeout: 5), "There is no padlock")
        for name in ["Unlock", "Cancel", "Use Another Assistant", "Locked"] { XCTAssertFalse(app.buttons[name].exists, "\(name) can be tapped") }
        // Until it goes, and the last ones may show that
        Thread.sleep(forTimeInterval: 0.4)
        var pictures: [Data?] = []
        while locked.exists, pictures.count < 40 { pictures.append(middle()) }
        let still = pictures.dropLast(2)
        print("STEPS pictures: \(pictures.count)")
        XCTAssertGreaterThanOrEqual(still.count, 2, "It was not seen for long enough")
        XCTAssertEqual(Set(still).count, 1, "The padlock moves")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 8), "It did not open")
        Thread.sleep(forTimeInterval: 1)
        print("STEPS tapped: \(steps)")
        XCTAssertEqual(steps, ["curtain locked", "new view", "asks", "inactive", "answers", "active", "opens", "selects", "curtain goes"])
        XCTAssertFalse(app.navigationBars["Assistants"].exists, "The sheet is still there")
        picture("padlock 2 opened")
    }

    /// The same for its settings, from both places, and for deleting it
    @MainActor func testThePadlockInTheSettings() {
        let opening = ["curtain locked", "new view", "asks", "inactive", "answers", "active", "opens", "curtain goes"]
        start("--dark", "--private", "--aside")
        openDrawer()
        app.buttons["assistant"].firstMatch.tap()
        let diary = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Diary'")).firstMatch
        XCTAssertTrue(diary.waitForExistence(timeout: 5))
        forget("lock.txt")
        diary.press(forDuration: 1)
        tap("Assistant Settings")
        XCTAssertTrue(app.staticTexts["Instructions"].waitForExistence(timeout: 8), "Its settings did not open")
        Thread.sleep(forTimeInterval: 1.5)
        print("STEPS settings: \(steps)")
        XCTAssertEqual(steps, opening)
        XCTAssertFalse(app.navigationBars["Assistants"].exists, "The sheet is still there")
        picture("padlock 3 settings")

        app.terminate()
        start("--dark", "--private", "--aside")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        XCTAssertTrue(listed.waitForExistence(timeout: 5))
        forget("lock.txt")
        listed.tap()
        XCTAssertTrue(app.staticTexts["Instructions"].waitForExistence(timeout: 8), "Its settings did not open from the list")
        Thread.sleep(forTimeInterval: 1.5)
        print("STEPS list: \(steps)")
        XCTAssertEqual(steps, opening)

        app.terminate()
        start("--dark", "--private", "--aside")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        XCTAssertTrue(listed.waitForExistence(timeout: 5))
        forget("lock.txt")
        listed.swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        let sure = app.alerts.buttons["Delete"]
        XCTAssertTrue(sure.waitForExistence(timeout: 8), "It did not ask")
        Thread.sleep(forTimeInterval: 1.5)
        print("STEPS deleting: \(steps)")
        XCTAssertEqual(steps, opening)
        picture("padlock 4 deleting")
        sure.tap()
        XCTAssertTrue(listed.waitForNonExistence(timeout: 5))
    }

    /// Back after a long time: the screen with the padlock is not swapped for the one of the app switcher before it goes
    @MainActor func testThePadlockAfterALongTime() {
        start("--light", "--private", "--aside", "--impatient", "--slow-face")
        openDrawer()
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 12))
        Thread.sleep(forTimeInterval: 1)
        tap("Hidden rainfall")
        XCTAssertTrue(app.staticTexts["Nobody will hear of it."].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        forget("lock.txt")
        app.activate()
        waitForTheAnswer()
        print("STEPS back: \(steps)")
        XCTAssertEqual(steps.firstIndex(of: "asks").map { Array(steps[$0...]) }, ["asks", "inactive", "answers", "active", "opens", "curtain goes"])
        XCTAssertTrue(app.staticTexts["Nobody will hear of it."].exists, "The chat is gone")
    }

    /// Without a face the padlock goes again, and nothing was opened. Another tap asks again.
    @MainActor func testWithoutAFace() {
        forget(Self.face)
        forget("lock.txt")
        start("--dark", "--private", "--faceless", "--slow-face")
        openDrawer()
        for turn in 1...2 {
            pick("Diary")
            waitForTheAnswer()
            XCTAssertEqual(steps.filter { $0 == "asks" }.count, turn, "It asks once each time")
            XCTAssertTrue(app.navigationBars["Assistants"].isHittable, "It did not go back to where it was tapped")
            if turn == 1 { picture("private 4a without a face") }
            app.navigationBars["Assistants"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)), withVelocity: 1500, thenHoldForDuration: 0)
            XCTAssertTrue(app.navigationBars["Assistants"].waitForNonExistence(timeout: 5), "The list under the curtain cannot be pulled down")
        }
        XCTAssertFalse(row("Hidden rainfall").exists)
        XCTAssertFalse(app.buttons["assistant"].firstMatch.label.hasSuffix("Diary"), "It was chosen")

        // Its settings, from the same sheet
        app.buttons["assistant"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Assistants"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.6)
        app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Diary'")).firstMatch.press(forDuration: 1)
        tap("Assistant Settings")
        waitForTheAnswer()
        XCTAssertFalse(app.staticTexts["Instructions"].exists)
        XCTAssertTrue(app.navigationBars["Assistants"].isHittable, "Its settings did not go back to the sheet")
        app.navigationBars["Assistants"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)), withVelocity: 1500, thenHoldForDuration: 0)
        XCTAssertTrue(app.navigationBars["Assistants"].waitForNonExistence(timeout: 5))

        // And from the list in the settings, which a page has to go back to
        tap("Settings")
        tap("Assistants")
        for _ in 1...2 {
            XCTAssertTrue(listed.waitForExistence(timeout: 5))
            listed.tap()
            waitForTheAnswer()
            XCTAssertFalse(app.staticTexts["Instructions"].exists)
            XCTAssertTrue(listed.isHittable, "It did not go back to the list")
        }
        picture("private 4 back in the list")
        XCTAssertEqual(steps.filter { $0 == "asks" }.count, 5)
        showFace()
        listed.tap()
        XCTAssertTrue(app.staticTexts["Instructions"].waitForExistence(timeout: 12), "Its settings did not open")
        XCTAssertTrue(locked.waitForNonExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        forget(Self.face)
        for _ in 0..<3 {
            back()
            Thread.sleep(forTimeInterval: 1)
        }
        openDrawer()
        // Open is open, until the app was left
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 5))
    }

    /// The message box is there for the tests only when the chat is
    @MainActor private func closeDrawer() {
        XCTAssertTrue(locked.waitForNonExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        XCTAssertTrue(app.textViews["message"].waitForExistence(timeout: 5), "The chat is not there")
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor private func leaveAndComeBack() {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        forget("lock.txt")
        app.activate()
    }

    /// Left for too long and refused: a new chat with the default assistant, and nothing of the private one is seen on the way, sheets included
    @MainActor func testFallingBackToTheDefaultAssistant() {
        showFace()
        start("--light", "--private", "--faceless", "--impatient", "--slow-face")
        openDrawer()
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 12))
        tap("Hidden rainfall")
        let message = app.staticTexts["Nobody will hear of it."]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Select Model"].waitForExistence(timeout: 5))
        forget(Self.face)
        leaveAndComeBack()
        XCTAssertTrue(locked.waitForExistence(timeout: 6), "It is still open")
        XCTAssertFalse(app.buttons["Conversation list"].isHittable, "The chat can be used")
        waitForTheAnswer()
        print("STEPS refused: \(steps)")
        XCTAssertEqual(steps.firstIndex(of: "asks").map { Array(steps[$0...]) }, ["asks", "answers", "stays locked", "falls back", "curtain goes"])
        XCTAssertFalse(app.staticTexts["Select Model"].exists, "The sheet over the chat is still there")
        XCTAssertFalse(message.exists, "The private chat is still there")
        picture("private 5 fallen back")
        openDrawer()
        XCTAssertFalse(app.buttons["assistant"].firstMatch.label.hasSuffix("Diary"))
        XCTAssertTrue(app.buttons["Rainfall chart"].waitForExistence(timeout: 5))

        // What was typed there comes back with its assistant
        showFace()
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 12))
        closeDrawer()
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Dear diary")
        forget(Self.face)
        leaveAndComeBack()
        waitForTheAnswer()
        XCTAssertFalse((box.value as? String ?? "").contains("Dear diary"), "What was typed is shown to others")
        showFace()
        openDrawer()
        pick("Diary")
        XCTAssertTrue(row("Hidden rainfall").waitForExistence(timeout: 12))
        closeDrawer()
        XCTAssertTrue((box.value as? String ?? "").contains("Dear diary"), "What was typed is gone")
    }

    /// A page of a private assistant over a chat of another one: the page goes, and the chat stays as it was
    @MainActor func testFallingBackFromThePage() {
        showFace()
        start("--dark", "--private", "--faceless", "--impatient", "--slow-face")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Half a thought")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        XCTAssertTrue(listed.waitForExistence(timeout: 5))
        listed.tap()
        XCTAssertTrue(app.staticTexts["Instructions"].waitForExistence(timeout: 12))
        Thread.sleep(forTimeInterval: 1)
        tap("Instructions")
        Thread.sleep(forTimeInterval: 1)
        forget(Self.face)
        leaveAndComeBack()
        waitForTheAnswer()
        XCTAssertFalse(steps.contains("falls back"), "The chat made way, though it is not private")
        XCTAssertTrue(listed.isHittable, "It did not go back to the list")
        picture("private 5b back in the list")
        for _ in 0..<2 {
            back()
            Thread.sleep(forTimeInterval: 1)
        }
        closeDrawer()
        XCTAssertTrue((box.value as? String ?? "").contains("Half a thought"), "What was typed is gone")
    }

    /// With nothing else to show the padlock stays, does not ask again by itself, and a tap tries again
    @MainActor func testWhenAllAssistantsArePrivate() {
        forget(Self.face)
        forget("lock.txt")
        start("--dark", "--private", "--all-private", "--faceless")
        XCTAssertTrue(locked.waitForExistence(timeout: 5), "It started open")
        Thread.sleep(forTimeInterval: 4)
        XCTAssertTrue(locked.exists, "It opened without a face")
        XCTAssertEqual(steps.filter { $0 == "asks" }.count, 1, "It asks again and again")
        picture("private 5c all private")
        showFace()
        locked.tap()
        XCTAssertTrue(locked.waitForNonExistence(timeout: 8), "It did not open")
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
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
