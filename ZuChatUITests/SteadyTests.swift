import XCTest

/// What must stay as it is while something else moves
final class SteadyTests: Walk {
    /// In each frame while the box was moved: the room left for it, where the chat was, and how far the box was stretched
    private func frames(_ name: String, line: UInt = #line) -> (rooms: [Double], places: [Double]) {
        let rows = (written("steady.txt") ?? "").split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }.filter { $0.count == 3 }
        let rooms = rows.map { $0[0] }, places = rows.map { $0[1] }, stretch = rows.map { $0[2] }
        print("STEADY \(name): \(rows.count) frames, room \(rooms.min() ?? -1) to \(rooms.max() ?? -1), chat \(places.min() ?? -1) to \(places.max() ?? -1), stretched \(stretch.min() ?? -1) to \(stretch.max() ?? -1)")
        XCTAssertGreaterThan(rows.count, 4, "\(name): hardly anything was drawn", line: line)
        // After a flick it can be there in the first frame, so only where it ends counts
        XCTAssertEqual(stretch.last ?? -1, name.hasPrefix("larger") ? 1 : 0, accuracy: 0.1, "\(name): the box did not change", line: line)
        XCTAssertLessThan((rooms.max() ?? 999) - (rooms.min() ?? 0), 0.6, "\(name): the chat was told of a larger box", line: line)
        return (rooms, places)
    }

    /// Makes the box larger or smaller, slowly or with a flick
    @MainActor private func swipe(_ box: XCUIElement, by way: Double, at speed: Double) {
        forget("steady.txt")
        let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: way < 0 ? 0.5 : 0.3))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: way)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
    }

    @MainActor private func openKeyboard(_ box: XCUIElement) {
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30), "A tap did not open the keyboard")
        Thread.sleep(forTimeInterval: 2)
    }

    /// A larger box reaches over the chat, which does not move for it in any frame: at its end, and scrolled up
    @MainActor func testTheChatStaysBehindTheBox() {
        start("--dark")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2)
        let box = app.textViews["message"]
        for place in ["at the end", "scrolled up"] {
            if place == "scrolled up" {
                app.swipeDown(velocity: .slow)
                Thread.sleep(forTimeInterval: 1.5)
            }
            openKeyboard(box)
            for (name, way, speed) in [("larger", -150.0, 300.0), ("smaller", 160, 300), ("larger with a flick", -60, 1500), ("smaller with a flick", 80, 1500)] {
                swipe(box, by: way, at: speed)
                let places = frames("\(name) \(place)").places
                XCTAssertLessThan((places.max() ?? 999) - (places.min() ?? 0), 0.8, "\(name) \(place): the chat moved")
            }
        }
        picture("steady 1 after the swipes")
    }

    /// The same while a reply is written, where the chat only ever goes on
    @MainActor func testTheChatStaysBehindTheBoxDuringAReply() {
        start("--light")
        let box = app.textViews["message"]
        openKeyboard(box)
        box.typeText("A long reply")
        tap("Send")
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 10))
        // Until it is longer than the screen
        Thread.sleep(forTimeInterval: 12)
        openKeyboard(box)
        for (name, way, speed) in [("larger", -150.0, 300.0), ("smaller", 160, 300), ("larger with a flick", -60, 1500), ("smaller with a flick", 80, 1500)] {
            swipe(box, by: way, at: speed)
            let places = frames("\(name) during a reply").places
            XCTAssertLessThan(zip(places, places.dropFirst()).map { $0 - $1 }.max() ?? 999, 0.8, "\(name): the chat went back")
        }
        XCTAssertTrue(app.buttons["Stop"].exists, "The reply was over too early")
        picture("steady 2 during a reply")
    }

    /// How much the brightness changes from one point to the next in the middle of the chat. Much less when that is blurred.
    @MainActor private func sharpness(_ name: String) -> Double {
        let shot = app.screenshot()
        let kept = XCTAttachment(screenshot: shot)
        kept.name = name
        kept.lifetime = .keepAlways
        add(kept)
        let image = shot.image.cgImage!
        let part = image.cropping(to: CGRect(x: image.width * 62 / 100, y: image.height * 25 / 100, width: image.width * 33 / 100, height: image.height * 45 / 100))!
        var pixels = [UInt8](repeating: 0, count: part.width * part.height)
        let context = CGContext(data: &pixels, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        var sum = 0
        for row in 0..<part.height { for x in 1..<part.width { sum += abs(Int(pixels[row * part.width + x]) - Int(pixels[row * part.width + x - 1])) } }
        return Double(sum) / Double(pixels.count)
    }

    /// With the sidebar held half closed the chat is sharp, whatever happened in the settings before. One test for each way, as iOS waits a minute for the sidebar that is held.
    @MainActor private func isSharp(after name: String, _ visit: () -> Void) {
        start("--light", "--held")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1.5)
        openDrawer()
        visit()
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertTrue(app.buttons["Statistics"].isHittable, "\(name): the list is not open")
        picture("sharp \(name) open")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -app.frame.width * 0.5, dy: 0)), withVelocity: 200, thenHoldForDuration: 0.2)
        Thread.sleep(forTimeInterval: 0.5)
        let value = sharpness("sharp \(name) held")
        print("SHARP \(name): \(value)")
        // 2.5 when it is sharp, 0.01 when it is not
        XCTAssertGreaterThan(value, 1.5, "\(name): the chat is out of focus")
    }

    @MainActor private func openSettings() {
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
    }

    @MainActor private func pull(from start: Double, to end: Double, at speed: Double, holding: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.6))
            .press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.6)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: holding)
    }

    @MainActor func testTheChatIsSharp() { isSharp(after: "without settings") {} }

    @MainActor func testTheChatIsSharpAfterTheSettings() {
        isSharp(after: "short visit") {
            openSettings()
            back()
        }
    }

    @MainActor func testTheChatIsSharpAfterASwipeBack() {
        isSharp(after: "swiped back") {
            openSettings()
            pull(from: 0.3, to: 0.95, at: 1200, holding: 0)
        }
    }

    @MainActor func testTheChatIsSharpAfterASwipeGivenUp() {
        isSharp(after: "given up once") {
            openSettings()
            pull(from: 0.3, to: 0.5, at: 200, holding: 0.5)
            Thread.sleep(forTimeInterval: 1)
            back()
        }
    }

    @MainActor func testTheChatIsSharpAfterManyPages() {
        isSharp(after: "deep visit") {
            openSettings()
            for page in ["Appearance", "Code Blocks"] {
                tap(page)
                XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 5))
            }
            for _ in 1...3 {
                back()
                Thread.sleep(forTimeInterval: 0.8)
            }
        }
    }

    @MainActor func testTheChatIsSharpAfterTheAppWasLeft() {
        isSharp(after: "app left") {
            openSettings()
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 2)
            app.activate()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
            back()
        }
    }
}
