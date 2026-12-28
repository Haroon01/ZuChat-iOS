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
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        picture("send 3 done")
        app.buttons.matching(identifier: "More options").allElementsBoundByIndex.last { $0.isHittable && $0.frame.minY > 150 && $0.frame.maxX < 200 }?.tap()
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
        XCTAssertTrue(app.buttons["Regenerate"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 4)
        picture("pin 2 done")
        let sent = app.staticTexts["Stay up there"].firstMatch
        XCTAssertTrue(sent.exists && sent.frame.minY > 60 && sent.frame.minY < 330, "The message is at \(sent.frame)")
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
        XCTAssertFalse(app.buttons["Confirm"].exists)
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
