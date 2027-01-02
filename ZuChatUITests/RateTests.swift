import XCTest

/// How often the app asks the screen to be drawn. The simulators cannot show 120 frames a second, but they show what is asked for.
final class RateTests: Walk {
    private struct Change { let name: String, rate: Int }

    private func changes() -> [Change] {
        ((try? String(contentsOf: Self.out.appending(path: "rates.txt"), encoding: .utf8)) ?? "").split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ")
            return parts.count == 3 ? Change(name: String(parts[1]), rate: Int(parts[2]) ?? -1) : nil
        }
    }

    /// What is asked for now
    private func asked() -> [String: Int] { Dictionary(changes().map { ($0.name, $0.rate) }) { $1 }.filter { $0.value > 0 } }

    /// The highest rate of this clock since then, and nothing is asked for in the end
    @MainActor private func highest(_ name: String, while action: () -> Void, _ text: String, rest: Double = 1.5, line: UInt = #line) {
        let before = changes().count
        action()
        Thread.sleep(forTimeInterval: rest)
        let new = changes().dropFirst(before)
        print("RATE \(text): " + new.map { "\($0.name) \($0.rate)" }.joined(separator: ", "))
        XCTAssertEqual(new.filter { $0.name == name }.map(\.rate).max(), 120, "\(text) does not ask for 120", line: line)
        XCTAssertEqual(asked(), [:], "\(text): the screen cannot rest", line: line)
    }

    @MainActor private func swipe(_ from: (Double, Double), _ to: (Double, Double), at speed: Double = 600) {
        app.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
            .press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
    }

    @MainActor func testMovementsAskFor120AndThenRest() {
        forget("rates.txt")
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(asked(), [:], "A chat at rest")
        highest("movement", while: { swipe((0.1, 0.35), (0.8, 0.35)) }, "Opening the sidebar")
        XCTAssertTrue(app.buttons["Statistics"].isHittable)
        highest("movement", while: { swipe((0.96, 0.5), (0.3, 0.5)) }, "Closing the sidebar")
        highest("movement", while: { swipe((0.7, 0.4), (0.3, 0.4)) }, "Pulling for the times")
        let box = app.textViews["message"]
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(asked(), [:], "With the keyboard")
        highest("movement", while: {
            let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -150)), withVelocity: 600, thenHoldForDuration: 0)
        }, "A larger box")
        app.buttons["New conversation"].tap()
        openDrawer()
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(asked(), [:], "A page at rest")
        highest("movement", while: { swipe((0.3, 0.6), (0.95, 0.6), at: 1200) }, "Swiping a page back")
        XCTAssertTrue(app.buttons["Statistics"].isHittable, "The page did not go")
    }

    /// The chat asks only while it follows the reply, and not at all when it is scrolled up
    @MainActor func testWritingAReply() {
        forget("rates.txt")
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("A long reply")
        let before = changes().count
        tap("Send")
        Thread.sleep(forTimeInterval: 10)
        let new = changes().dropFirst(before)
        XCTAssertEqual(new.filter { $0.name == "movement" }.map(\.rate).max(), 120, "The message flies without asking")
        XCTAssertGreaterThan(new.filter { $0.name == "chat" && $0.rate == 0 }.count, 2, "The chat never rests in between")
        XCTAssertLessThanOrEqual(new.filter { $0.name == "letters" }.map(\.rate).max() ?? 999, 60)
        app.swipeDown(velocity: .slow)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(app.buttons["Stop"].exists, "The reply was over too early")
        print("RATE scrolled up during a reply: \(asked())")
        XCTAssertNil(asked()["chat"], "It follows a reply that nobody follows")
        XCTAssertNil(asked()["movement"])
        XCTAssertLessThanOrEqual(asked()["letters"] ?? 0, 30, "Letters that cannot be seen")
        tap("Stop")
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(asked(), [:], "After the reply")
    }

    /// It floats slowly, looks faster, flies as fast as it can, and sleeps when it is left alone
    @MainActor func testTheGhostAtRest() {
        forget("rates.txt")
        start("--light")
        app.buttons["Temporary Chat"].tap()
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(asked(), ["ghost": 30])
        Thread.sleep(forTimeInterval: 22)
        XCTAssertEqual(asked(), [:], "The ghost never rests")
        picture("rate 1 a ghost at rest")
        let box = app.textViews["message"], before = changes().count
        box.tap()
        box.typeText("Hello")
        XCTAssertTrue(changes().dropFirst(before).contains { $0.name == "ghost" && $0.rate == 60 }, "It does not look up")
        let sent = changes().count
        tap("Send")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(changes().dropFirst(sent).contains { $0.name == "ghost" && $0.rate == 120 }, "It does not fly")
        waitForReply()
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(asked(), [:])
    }

    /// How many frames took longer than 120 in a second allow. On a slow simulator one or two can.
    private func slow(_ file: String, _ text: String, line: UInt = #line) {
        let work = written(file) ?? "nothing", numbers = work.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }
        print("WORK \(text): \(work)")
        guard numbers.count >= 5 else { return XCTFail("\(text): nothing was measured", line: line) }
        XCTAssertGreaterThan(numbers[0], 60, "\(text): hardly any frames", line: line)
        XCTAssertLessThan(numbers[4], numbers[0] * 0.05, "\(text): too many slow frames", line: line)
    }

    /// Opens the list slowly over chats of different lengths, which must not make it slower
    @MainActor func testWorkWhileTheListOpens() {
        start("--light", "--frames")
        for chat in ["", "One long reply", "Three long replies"] {
            if !chat.isEmpty {
                openDrawer()
                tap(chat)
            }
            Thread.sleep(forTimeInterval: 3)
            for turn in 1...2 {
                for name in ["finger.txt", "settle.txt"] { forget(name) }
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.35))
                from.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.35)), withVelocity: 200, thenHoldForDuration: 0.05)
                slow("finger.txt", "\(chat.isEmpty ? "empty" : chat) \(turn), finger")
                slow("settle.txt", "\(chat.isEmpty ? "empty" : chat) \(turn), settle")
                XCTAssertTrue(app.buttons["Statistics"].waitForExistence(timeout: 5))
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
    }

    /// A page that is swiped back slowly
    @MainActor func testWorkWhileAPageGoes() {
        start("--light")
        openDrawer()
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tap("Appearance")
        XCTAssertTrue(app.navigationBars["Appearance"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        for page in ["Appearance", "Settings"] {
            forget("page.txt")
            swipe((0.15, 0.6), (0.9, 0.6), at: 200)
            slow("page.txt", "\(page) goes")
            XCTAssertTrue(app.navigationBars[page].waitForNonExistence(timeout: 5), "\(page) did not go")
            Thread.sleep(forTimeInterval: 1)
        }
    }
}
