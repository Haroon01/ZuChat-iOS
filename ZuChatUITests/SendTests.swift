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
        app.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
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

    @MainActor func testSheets() {
        start("--light")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch.tap()
        picture("sheet 1 models")
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 1)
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
    }
}
