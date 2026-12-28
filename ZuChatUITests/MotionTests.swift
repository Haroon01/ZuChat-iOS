import XCTest

/// Uses the app the way a hand does while the screen is recorded, so that movements can be looked at frame by frame
final class MotionTests: Walk {
    @MainActor private func drag(_ from: CGVector, _ to: CGVector, speed: Double, hold: Double = 0) {
        app.coordinate(withNormalizedOffset: from).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: to), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: hold)
        Thread.sleep(forTimeInterval: 0.8)
    }

    /// Writes down when each part begins, in seconds of the clock
    @MainActor private func part(_ name: String) {
        print("PART \(Date.now.timeIntervalSince1970) \(name)")
        Thread.sleep(forTimeInterval: 0.4)
    }

    @MainActor func testMotion() {
        for mode in ["--light", "--dark"] {
            start(mode)
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) slow drag to the list")
            drag(CGVector(dx: 0.3, dy: 0.4), CGVector(dx: 0.75, dy: 0.4), speed: 250, hold: 0.5)
            part("\(mode) assistants")
            app.buttons["Default Assistant"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) another assistant")
            app.buttons["Cook"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1.2)
            XCTAssertTrue(app.buttons["Statistics"].isHittable, "The list should stay open")
            for (name, chat) in [("another chat", "Pancakes for four"), ("the open chat", "")] {
                let row = chat.isEmpty ? app.buttons.matching(NSPredicate(format: "isSelected == true AND label != 'Chat'")).firstMatch : app.buttons[chat]
                guard row.waitForExistence(timeout: 2) else { continue }
                part("\(mode) menu of \(name)")
                row.press(forDuration: 0.9)
                Thread.sleep(forTimeInterval: 0.8)
                part("\(mode) close the menu of \(name)")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
                Thread.sleep(forTimeInterval: 1.2)
            }
            part("\(mode) press a glass button")
            app.buttons["Statistics"].press(forDuration: 0.6)
            Thread.sleep(forTimeInterval: 1.2)
            back()
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) flick back to the chat")
            drag(CGVector(dx: 0.7, dy: 0.4), CGVector(dx: 0.2, dy: 0.4), speed: 1500)
            part("\(mode) model panel")
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) pull the panel away")
            drag(CGVector(dx: 0.5, dy: 0.42), CGVector(dx: 0.5, dy: 0.8), speed: 500)
            app.buttons["Conversation list"].tap()
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) new chat")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.8)
            app.buttons["New conversation"].tap()
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) swipe up for the keyboard")
            drag(CGVector(dx: 0.5, dy: 0.6), CGVector(dx: 0.5, dy: 0.42), speed: 350)
            part("\(mode) pull the keyboard down")
            let box = app.textViews["message"]
            box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3))
                .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.93)), withVelocity: 500, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) pull the chat down over the message box")
            app.buttons["Conversation list"].tap()
            Thread.sleep(forTimeInterval: 1)
            if !app.buttons["Default Assistant"].firstMatch.exists { app.buttons["Cook"].firstMatch.tap() }
            Thread.sleep(forTimeInterval: 0.6)
            if app.staticTexts["Assistants"].exists { app.buttons["Default Assistant"].firstMatch.tap() }
            Thread.sleep(forTimeInterval: 1)
            app.buttons["Everything Markdown can do"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
            box.tap()
            Thread.sleep(forTimeInterval: 1)
            app.swipeDown(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            part("\(mode) times beside a long message")
            drag(CGVector(dx: 0.85, dy: 0.35), CGVector(dx: 0.3, dy: 0.35), speed: 300, hold: 0.6)
            if !app.keyboards.firstMatch.exists { box.tap(); Thread.sleep(forTimeInterval: 1) }
            part("\(mode) the pull itself")
            drag(CGVector(dx: 0.5, dy: 0.25), CGVector(dx: 0.5, dy: 0.92), speed: 350, hold: 0.3)
            app.buttons["New conversation"].tap()
            Thread.sleep(forTimeInterval: 0.8)
            part("\(mode) flick up for the keyboard")
            drag(CGVector(dx: 0.5, dy: 0.6), CGVector(dx: 0.5, dy: 0.5), speed: 1500)
            part("\(mode) type and send")
            box.typeText("Hello")
            app.buttons["Send"].tap()
            Thread.sleep(forTimeInterval: 4)
            app.terminate()
        }
    }
}
