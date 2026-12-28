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

    /// The drawer uses the radius that iOS gives, which must be that of the screen
    @MainActor func testScreenCorners() {
        forget("corner.txt")
        start("--dark")
        openDrawer()
        picture("use 11 drawer corners")
        // The main screen moves with the finger and gives way to the list
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)), withVelocity: 400, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
        let radii = (written("corner.txt") ?? "").split(separator: " ").compactMap { Double($0) }
        print("CORNERS \(radii)")
        XCTAssertEqual(radii.first ?? 0, radii.last ?? -1, accuracy: 0.5)
        XCTAssertGreaterThan(radii.first ?? 0, 30)
    }

    /// Flicks the list closed and looks at every place the main screen was drawn at
    @MainActor func testFlickingTheDrawer() {
        start("--dark")
        openDrawer()
        Thread.sleep(forTimeInterval: 1.5)
        forget("slide.txt")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)), withVelocity: 1500, thenHoldForDuration: 0)
        let rows = (written("slide.txt") ?? "").split(separator: " ").map { $0.split(separator: ":").compactMap { Int($0) } }.filter { $0.count == 2 }
        print("SLIDE " + rows.map { "\($0[0] - rows[0][0]):\($0[1])" }.joined(separator: " "))
        guard rows.count > 10 else { return XCTFail("The flick was not drawn") }
        let steps = zip(rows, rows.dropFirst()).map { (time: $1[0] - $0[0], way: $1[1] - $0[1]) }
        print("SLIDE longest wait \(steps.map(\.time).max() ?? 0) ms, largest step \(steps.map { abs($0.way) }.max() ?? 0) pt")
        XCTAssertLessThanOrEqual(steps.map(\.way).max() ?? 0, 1, "The screen moved back during the flick")
        XCTAssertEqual(rows.last?[1] ?? -1, 0, accuracy: 1)
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
    }

    @MainActor func testBackupsRestore() {
        forget("backup.txt")
        start("--light", "--backup")
        XCTAssertEqual(written("backup.txt"), "own true\nandroid true")
        openDrawer()
        picture("use 10 drawer after an Android backup")
    }

    /// Pulls the message box down with the keyboard and compares the way of the finger with that of the box
    @MainActor private func pull(from place: CGVector, _ name: String) {
        forget("pull.txt")
        let box = app.textViews["message"]
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
        let from = box.coordinate(withNormalizedOffset: place)
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 260)), withVelocity: 250, thenHoldForDuration: 0.3)
        let rows = (written("pull.txt") ?? "").split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }
        print("PULL \(name): " + rows.map { "\($0)" }.joined(separator: " "))
        guard let first = rows.first, let last = rows.last, rows.count > 20 else { return XCTFail("\(name): the pull did not start") }
        let gaps = rows.map { ($0[1] - first[1]) - ($0[0] - first[0]) }
        XCTAssertGreaterThan(last[1] - first[1], 120, "\(name): the box did not move")
        XCTAssertLessThan(gaps.map(abs).max() ?? 999, 24, "\(name): the box is not under the finger")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "\(name): the keyboard is still open")
    }

    @MainActor func testPullingTheKeyboardDown() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        pull(from: CGVector(dx: 0.5, dy: 0.5), "text")
        picture("pull 1 closed")
        pull(from: CGVector(dx: 0.5, dy: 1.6), "buttons")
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
