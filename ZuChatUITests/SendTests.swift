import XCTest

final class SendTests: Walk {
    @MainActor func testSendingAndTheMessageMenu() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Hello there")
        picture("send 1 typed")
        tap("Send")
        Thread.sleep(forTimeInterval: 1)
        picture("send 2 writing")
        waitForReply()
        Thread.sleep(forTimeInterval: 2)
        picture("send 3 done")
        print("DIARY " + (written("diary.txt") ?? "empty").replacingOccurrences(of: "\n", with: "\nDIARY "))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Context '")).firstMatch.exists, "The size of the context is not shown")
        app.staticTexts["Hello there"].firstMatch.press(forDuration: 1)
        picture("send 4 message menu")
        tap("Create a fork")
        picture("send 5 fork")
        openDrawer()
        picture("send 6 drawer with the fork")
        // A swipe closes the drawer and opens it again
        forget("slide.txt")
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        let isClosed = app.buttons["Conversation list"].isHittable
        // Each frame as time:place
        XCTAssertTrue(isClosed, "The swipe did not close the drawer: \(isClosed ? "" : written("slide.txt") ?? "it never moved")")
        app.swipeRight()
        Thread.sleep(forTimeInterval: 1)
        picture("send 7 drawer by swipe")
    }

    @MainActor func testASentMessageStaysAtTheTop() {
        start("--light", "--pin")
        openDrawer()
        tap("Everything Markdown can do")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Stay up there")
        tap("Send")
        Thread.sleep(forTimeInterval: 2)
        picture("pin 1 writing")
        waitForReply()
        Thread.sleep(forTimeInterval: 4)
        picture("pin 2 done")
        let sent = app.staticTexts["Stay up there"].firstMatch, place = sent.frame.minY
        print("PLACE of the sent message: \(place)")
        print("DIARY " + (written("diary.txt") ?? "empty").replacingOccurrences(of: "\n", with: "\nDIARY "))
        XCTAssertTrue(place > 130 && place < 230, "The message is at \(sent.frame)")
        // Taps have to land on what is seen
        guard let bar = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Thought for'")).allElementsBoundByIndex.first(where: { $0.frame.minY > place }) else { return XCTFail("No thinking found") }
        let thinking = bar.frame.midY
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: thinking)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        picture("pin 2 thinking opened")
        XCTAssertEqual(sent.frame.minY, place, accuracy: 1, "Opening the thinking moved the chat")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: thinking)).tap()
        Thread.sleep(forTimeInterval: 1.5)
        // It is there again after the keyboard was open
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 3)
        let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 330)), withVelocity: 600, thenHoldForDuration: 0.05)
        Thread.sleep(forTimeInterval: 2)
        picture("pin 3 after the keyboard")
        XCTAssertEqual(sent.frame.minY, place, accuracy: 1)
    }

    /// What the app wrote down of each frame: the time, the top of the sent message, the top of the text field, the chat, and its goal
    @MainActor private func film(_ name: String) -> [[Double]] {
        let rows = (written("sent.txt") ?? "").split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }.filter { $0.count == 5 }
        print("SLIDE \(name): " + rows.map { $0.map { String(Int($0)) }.joined(separator: " ") }.joined(separator: " | "))
        return rows.filter { $0[1] < 5000 }
    }

    /// With the keyboard open, a sent message goes down with the text field, in one go and never over the place where it stays
    @MainActor func testSendingWithTheKeyboardOpen() {
        start("--light")
        let box = app.textViews["message"]
        for (name, chat, text) in [("new", nil, "Hello there"), ("short", "Fixing a dripping tap", "Hello there"), ("long", "Everything Markdown can do", "Hello there"),
                                   ("long again", nil, "First line\nSecond line\nThird line")] {
            if let chat {
                openDrawer()
                tap(chat)
                Thread.sleep(forTimeInterval: 1.5)
            }
            box.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
            box.typeText(text)
            Thread.sleep(forTimeInterval: 1)
            forget("sent.txt")
            tap("Send")
            let rows = film(name)
            guard let low = rows.last?[2], let first = rows.first, let settled = rows.firstIndex(where: { abs($0[2] - low) < 1.5 }), settled > 2 else {
                XCTFail("\(name): the text field did not go down")
                continue
            }
            let way = rows[...settled]
            for (old, new) in zip(way, way.dropFirst()) {
                let step = new[1] - old[1], least = min(0, new[2] - old[2])
                XCTAssertGreaterThan(step, least - 4, "\(name): the message goes up at \(Int(new[0])) ms")
                XCTAssertLessThan(step, max(0, new[2] - old[2]) + 6, "\(name): the message jumps at \(Int(new[0])) ms")
            }
            // It begins on the text field, higher with each line more
            let tall = 60 + 22 * Double(text.split(separator: "\n").count - 1)
            if name.hasPrefix("long") { XCTAssertGreaterThan(way.map { $0[1] }.min() ?? 0, first[2] - tall, "\(name): the message leaves the text field") }
            waitForReply()
            picture("send 8 with the keyboard, \(name)")
        }
    }

    /// A message that is kept at the top goes there in one go and never comes down again, also when the keyboard closes late
    @MainActor private func pinning(_ arguments: String...) {
        for (name, chat, text) in [("new", nil, "Hello there"), ("short", "Fixing a dripping tap", "Hello there"), ("long", "Everything Markdown can do", "Hello there"),
                                   ("long again", nil, "First line\nSecond line\nThird line")] {
            if name == "new" { arguments.isEmpty ? start("--light", "--pin") : start("--light", "--pin", arguments[0]) }
            if let chat {
                openDrawer()
                tap(chat)
                Thread.sleep(forTimeInterval: 1.5)
            }
            let box = app.textViews["message"]
            box.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
            box.typeText(text)
            Thread.sleep(forTimeInterval: 1)
            forget("sent.txt")
            tap("Send")
            let rows = film("pinned, \(name) \(arguments)")
            guard let last = rows.last else {
                XCTFail("\(name): the message is not in the chat")
                continue
            }
            for (old, new) in zip(rows, rows.dropFirst()) { XCTAssertLessThan(new[1] - old[1], 4, "\(name): the message comes down at \(Int(new[0])) ms") }
            XCTAssertEqual(last[1], 130, accuracy: 10, "\(name): the message is not at the top")
            XCTAssertGreaterThan(last[2], 700, "\(name): the text field did not go down")
            waitForReply()
            picture("pin 5 \(name) \(arguments)")
        }
    }

    @MainActor func testPinningWithTheKeyboardOpen() { pinning() }
    @MainActor func testPinningWithALateKeyboard() { pinning("--late") }

    /// A finger on the chat takes it from where it is, also while a message is kept at the top
    @MainActor func testAFingerOnAPinnedMessage() {
        start("--light", "--pin", "--long-film")
        openDrawer()
        tap("Everything Markdown can do")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Stay up there")
        forget("sent.txt")
        tap("Send")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 60)), withVelocity: 100, thenHoldForDuration: 0.3)
        let rows = film("a finger")
        // Until the text field is down, the chat goes with it
        guard let low = rows.last?[2], let settled = rows.firstIndex(where: { abs($0[2] - low) < 1.5 }) else { return XCTFail("The message is not in the chat") }
        let after = rows[settled...]
        for (old, new) in zip(after, after.dropFirst()) {
            XCTAssertLessThan(abs(new[1] - old[1]), 90, "The chat jumps at \(Int(new[0])) ms")
        }
        XCTAssertGreaterThan(after.map { $0[1] }.max() ?? 0, rows[settled][1] + 20, "The finger did not move the chat")
        picture("pin 4 after a finger")
    }

    @MainActor func testSheets() {
        start("--light")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch.tap()
        picture("sheet 1 models")
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)
        // Held, the model's button has the menu for thinking
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Extra high"].waitForExistence(timeout: 3), "There is no menu for thinking")
        picture("sheet 2 thinking")
        app.buttons["High"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model' AND value CONTAINS 'High'")).firstMatch.waitForExistence(timeout: 3), "The strength was not changed")
        picture("sheet 2b strength beside the model")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1)
        app.buttons.matching(identifier: "More options").allElementsBoundByIndex.last { $0.isHittable && $0.frame.maxX > 250 && $0.frame.minY > 400 }?.tap()
        picture("sheet 3 plus")
        tap("Compress History")
        picture("sheet 4 compress")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.buttons["Compress"].exists)
    }

    @MainActor func testAFailedRequest() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("fail please")
        tap("Send")
        XCTAssertTrue(app.staticTexts["The demo was asked to fail"].waitForExistence(timeout: 20))
        picture("failure")
        XCTAssertTrue(app.buttons["Retry"].isHittable, "A failed reply cannot be asked for again")
        // It fails again and says so once
        app.buttons["Retry"].tap()
        XCTAssertTrue(app.buttons["Retry"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'The demo was asked to fail'")).count, 1)
    }

    @MainActor func testRetryingAFailedReply() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("fail once")
        tap("Send")
        let retry = app.buttons["Retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 20))
        retry.tap()
        waitForReply()
        XCTAssertFalse(retry.exists)
        picture("failure 2 after the retry")
    }

    @MainActor func testGoingOnAfterTheLimit() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("cut it short")
        tap("Send")
        let goOn = app.buttons["Continue"]
        XCTAssertTrue(goOn.waitForExistence(timeout: 20), "Nothing says that the reply was cut off")
        picture("cut off 1")
        goOn.tap()
        waitForReply()
        XCTAssertFalse(goOn.exists)
        picture("cut off 2 after going on")
    }

    /// The text stays in the box until there is a connection
    @MainActor func testWithoutAConnection() {
        forget("online.txt")
        start("--light", "--unconnected")
        let notice = app.staticTexts["No connection"], box = app.textViews["message"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "Nothing says that there is no connection")
        box.tap()
        box.typeText("Hello there")
        tap("Send")
        Thread.sleep(forTimeInterval: 1)
        picture("no connection")
        XCTAssertEqual(box.value as? String, "Hello there", "The message is gone from the text field")
        XCTAssertFalse(app.buttons["Stop"].exists)
        try? "yes".write(to: Self.out.appending(path: "online.txt"), atomically: true, encoding: .utf8)
        XCTAssertTrue(notice.waitForNonExistence(timeout: 10))
        tap("Send")
        waitForReply()
        forget("online.txt")
    }
}
