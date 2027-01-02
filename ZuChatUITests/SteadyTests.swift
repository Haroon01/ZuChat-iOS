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

    /// With the sidebar held half closed the chat is sharp, whatever happened in the settings before
    @MainActor func testTheChatIsSharpAfterTheSettings() {
        func half(_ name: String, _ visit: () -> Void) -> Double {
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
            app.terminate()
            return value
        }
        func settings() {
            tap("Settings")
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.8)
        }
        let plain = half("without settings") {}
        print("SHARP without settings: \(plain)")
        XCTAssertGreaterThan(plain, 0.5, "There is nothing to see")
        let ways: [(String, () -> Void)] = [
            ("short visit", {
                settings()
                self.back()
            }),
            ("swiped back", {
                settings()
                self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
                    .press(forDuration: 0.02, thenDragTo: self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.6)), withVelocity: 1200, thenHoldForDuration: 0)
            }),
            ("given up once", {
                settings()
                self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
                    .press(forDuration: 0.05, thenDragTo: self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)), withVelocity: 200, thenHoldForDuration: 0.5)
                Thread.sleep(forTimeInterval: 1)
                self.back()
            }),
            ("deep visit", {
                settings()
                for page in ["Appearance", "Code Blocks"] {
                    self.tap(page)
                    XCTAssertTrue(self.app.navigationBars[page].waitForExistence(timeout: 5))
                }
                for _ in 1...3 {
                    self.back()
                    Thread.sleep(forTimeInterval: 0.8)
                }
            }),
            ("app left", {
                settings()
                XCUIDevice.shared.press(.home)
                Thread.sleep(forTimeInterval: 2)
                self.app.activate()
                XCTAssertTrue(self.app.navigationBars["Settings"].waitForExistence(timeout: 10))
                self.back()
            }),
        ]
        for (name, visit) in ways {
            let value = half(name, visit)
            print("SHARP \(name): \(value)")
            XCTAssertEqual(value, plain, accuracy: plain * 0.08, "\(name): the chat is out of focus")
        }
    }
}
