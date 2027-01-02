import XCTest

/// Does what is done with a chat every day
final class UseTests: Walk {
    @MainActor func testAnsweringAQuestion() {
        start("--light")
        openDrawer()
        tap("Choosing a laptop")
        tap("Under £500")
        tap("Send Answer")
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5) || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'made-up reply'")).firstMatch.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 5)
        picture("use 1 answered")
    }

    /// One card after the other, there and back, and nothing is sent before the last one
    @MainActor func testAnsweringManyQuestions() {
        start("--light")
        openDrawer()
        tap("Planning a holiday")
        XCTAssertTrue(app.staticTexts["1 of 4"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["What do you like?"].exists)
        picture("use 1b first question")
        tap("The coast")
        XCTAssertTrue(app.staticTexts["2 of 4"].waitForExistence(timeout: 5), "A choice does not go on")
        XCTAssertFalse(app.buttons["Next"].isEnabled)
        tap("Museums")
        tap("Walking")
        tap("Something else…")
        // Of either kind, once it is there
        let field = app.textFields["Answer"].waitForExistence(timeout: 5) ? app.textFields["Answer"] : app.textViews["Answer"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        field.tap()
        field.typeText("Trains")
        picture("use 1c something else")
        tap("Next")
        XCTAssertTrue(app.staticTexts["3 of 4"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Something else…"].exists, "It takes no typed answer")
        tap("Back")
        XCTAssertTrue(app.staticTexts["2 of 4"].waitForExistence(timeout: 5))
        tap("Next")
        tap("Skip")
        XCTAssertTrue(app.staticTexts["4 of 4"].waitForExistence(timeout: 5))
        tap("Skip")
        XCTAssertTrue(app.staticTexts["Your Answers"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Walking, Museums, Trains'")).firstMatch.exists, "The answer was lost")
        picture("use 1d all answers")
        // One can still be changed, and leads back to the last card
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Is a car all right?'")).firstMatch.tap()
        tap("Yes")
        XCTAssertTrue(app.staticTexts["Your Answers"].waitForExistence(timeout: 5))
        tap("Send Answers")
        waitForReply()
        picture("use 1e answered")
    }

    @MainActor func testVersionsAndEditing() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        // The menu of the reply that has two versions
        app.staticTexts.allElementsBoundByIndex.last { $0.isHittable && $0.frame.minY > 150 && $0.frame.maxY < 600 && $0.frame.height > 15 }?.press(forDuration: 1)
        picture("use 2 menu of a reply")
        tap("Previous version")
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
        XCTAssertTrue(app.buttons["Statistics"].isHittable, "The list should stay open for another assistant")
        picture("use 6 new chat with the cook")
        openDrawer()
        tap("Pancakes for four")
        picture("use 7 chat with the cook")
    }

    /// One with many chats, whose deleting takes half a minute here, and then another one. Nothing waits for it, and a restart in the middle does not bring any of it back.
    @MainActor func testDeletingAssistants() {
        func row(_ name: String) -> XCUIElement { app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch }
        func open() {
            openDrawer()
            tap("Settings")
            tap("Assistants")
            XCTAssertTrue(app.navigationBars["Assistants"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.6)
        }
        start("--light", "--crowd", "--slow-deletes")
        open()
        for name in ["Default Assistant", "Cook"] {
            XCTAssertTrue(row(name).waitForExistence(timeout: 5), "\(name) is not in the list")
            row(name).swipeLeft()
            app.buttons["Delete"].firstMatch.tap()
            let sure = app.alerts.buttons["Delete"]
            XCTAssertTrue(sure.waitForExistence(timeout: 5), "It did not ask")
            sure.tap()
            XCTAssertTrue(row(name).waitForNonExistence(timeout: 4), "\(name) stayed in the list while it was being deleted")
            picture("deleting \(name)")
        }
        XCTAssertTrue(row("Helper 1").exists)
        // Back to something else while the work goes on
        back()
        back()
        openDrawer()
        XCTAssertFalse(app.buttons["Fixing a dripping tap"].exists)
        app.textFields["search"].tap()
        app.typeText("rainfall\n")
        Thread.sleep(forTimeInterval: 1)
        app.buttons["All Assistants"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rainfall chart'")).firstMatch.exists, "A chat of a deleted assistant was found")
        picture("deleting search")
        app.terminate()
        start("--light", "--crowd", "--slow-deletes", "--keep")
        open()
        XCTAssertTrue(row("Helper 1").waitForExistence(timeout: 5))
        for name in ["Default Assistant", "Cook"] { XCTAssertFalse(row(name).exists, "\(name) came back after a restart") }
        picture("deleting after a restart")
    }

    @MainActor func testRestartKeepsChats() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Remember me")
        tap("Send")
        waitForReply()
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
        start("--light")
        openDrawer()
        picture("use 11 drawer corners")
        // The main screen moves with the finger and gives way to the list
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)), withVelocity: 400, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
        // The chat reaches into the corners, where the screen is round by itself
        let image = app.screenshot().image.cgImage!
        for (x, y) in [(1, 1), (image.width - 2, 1), (1, image.height - 2), (image.width - 2, image.height - 2)] {
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
            print("PLACE corner \(x) \(y): \(pixel)")
        }
        picture("use 11 corners at rest")
        let radii = (written("corner.txt") ?? "").split(separator: " ").compactMap { Double($0) }
        print("CORNERS \(radii)")
        XCTAssertEqual(radii.first ?? 0, radii.last ?? -1, accuracy: 0.5)
        XCTAssertGreaterThan(radii.first ?? 0, 30)
    }

    /// The corners stay those of the screen while the main screen is held or moving, also right before its end, and go only at rest
    @MainActor func testCornersUnderAFinger() {
        start("--light")
        openDrawer()
        Thread.sleep(forTimeInterval: 1.5)
        let radius = Int((written("corner.txt") ?? "").split(separator: " ").first.flatMap { Double($0) } ?? -1)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5))
        // Closed slowly, and opened a little from the closed one and given up again
        for (name, start, way) in [("closed", from, -app.frame.width * 0.9), ("given up", app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)), 40)] {
            forget("corners.txt")
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: way, dy: 0)), withVelocity: 150, thenHoldForDuration: 0.5)
            let rows = (written("corners.txt") ?? "").split(separator: " ").map { $0.split(separator: ":").compactMap { Int($0) } }.filter { $0.count == 2 }
            print("PLACE corners \(name), \(radius): " + rows.filter { $0[0] < 20 }.map { "\($0[0]):\($0[1])" }.joined(separator: " "))
            XCTAssertTrue(rows.contains { (1..<14).contains($0[0]) }, "\(name): nothing was seen near the end")
            XCTAssertTrue(rows.allSatisfy { $0[0] == 0 || $0[1] == radius }, "\(name): the corners changed on the way")
            XCTAssertEqual(rows.last, [0, 0], "\(name): not square at rest")
        }
    }

    /// Flicks the list closed and looks at every place the main screen was drawn at
    @MainActor func testFlickingTheDrawer() {
        start("--dark")
        openDrawer()
        Thread.sleep(forTimeInterval: 1.5)
        forget("slide.txt")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)), withVelocity: 1500, thenHoldForDuration: 0)
        let rows = (written("slide.txt") ?? "").split(separator: " ").map { $0.split(separator: ":").compactMap { Int($0) } }.filter { $0.count == 2 }
        print("SLIDE " + rows.map { "\($0[0] - rows[0][0]):\($0[1])" }.joined(separator: " "))
        guard rows.count > 10 else { return XCTFail("The flick was not drawn") }
        let steps = zip(rows, rows.dropFirst()).map { (time: $1[0] - $0[0], way: $1[1] - $0[1]) }
        print("SLIDE longest wait \(steps.map(\.time).max() ?? 0) ms, largest step \(steps.map { abs($0.way) }.max() ?? 0) pt")
        XCTAssertLessThanOrEqual(steps.map(\.way).max() ?? 0, 1, "The screen moved back during the flick")
        XCTAssertEqual(rows.last?[1] ?? -1, 0, accuracy: 1)
        XCTAssertGreaterThanOrEqual(rows.map { $0[1] }.min() ?? -1, 0, "The screen went past its end")
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
    }

    /// The list and the chat stay as they are under a page
    @MainActor func testPagesLeaveTheDrawerOpen() {
        start("--light")
        openDrawer()
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        left.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)), withVelocity: 200, thenHoldForDuration: 0.4)
        Thread.sleep(forTimeInterval: 1)
        forget("slide.txt")
        left.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)), withVelocity: 1200, thenHoldForDuration: 0)
        picture("use 12 drawer after a page")
        XCTAssertTrue(app.buttons["Statistics"].isHittable, "The list is not open after the page")
        XCTAssertFalse(FileManager.default.fileExists(atPath: Self.out.appending(path: "slide.txt").path), "The chat moved")
    }

    /// The colour in the middle of a button and just inside its left edge, where there is only glass
    @MainActor private func glass(_ name: String) -> [Double] {
        let image = app.buttons[name].firstMatch.screenshot().image.cgImage!
        var pixels = [UInt8](repeating: 0, count: 40 * 40 * 4)
        let context = CGContext(data: &pixels, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 160, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: 40, height: 40))
        var tones: [Double] = []
        for (x, y) in [(20, 5), (20, 34), (8, 10)] {
            let start = (y * 40 + x) * 4
            let sum = Int(pixels[start]) + Int(pixels[start + 1]) + Int(pixels[start + 2])
            tones.append(Double(sum) / 3)
        }
        return tones
    }

    /// The buttons below the list keep their glass, however fast and from wherever the list is opened and closed
    @MainActor func testGlassAfterManySwipes() {
        start("--dark")
        openDrawer()
        Thread.sleep(forTimeInterval: 1)
        let names = ["Statistics", "Settings"], before = names.map { glass($0) }
        print("GLASS before \(before)")
        picture("use 50 glass before")
        for round in 0..<14 {
            // Also with a finger that comes down on the buttons, and turns around
            let height = [0.5, 0.93, 0.8, 0.94][round % 4]
            let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: height)), left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: height))
            right.press(forDuration: 0.01, thenDragTo: left, withVelocity: 2200, thenHoldForDuration: 0)
            if round % 3 == 0 { Thread.sleep(forTimeInterval: 0.3) }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
            start.press(forDuration: 0.01, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)), withVelocity: 2200, thenHoldForDuration: 0)
        }
        Thread.sleep(forTimeInterval: 1)
        openDrawer()
        Thread.sleep(forTimeInterval: 1)
        picture("use 51 glass after")
        for (name, old) in zip(names, before) {
            let new = glass(name)
            print("GLASS \(name) \(new)")
            XCTAssertLessThan(zip(old, new).map { abs($0 - $1) }.max() ?? 99, 12, "\(name) lost its glass")
        }
    }

    /// The top and the bar at the bottom stay, and the title of a day waits below the folders
    @MainActor func testBarsOfTheDrawer() {
        start("--light")
        openDrawer()
        picture("use 49 drawer")
        let search = app.textFields["search"], place = search.frame
        let bar = ["Statistics", "Settings", "assistant"].map { app.buttons[$0].firstMatch }, frames = bar.map(\.frame)
        let chip = app.buttons["Trips"].frame, sort = app.buttons["Sort chats"].frame
        XCTAssertEqual(chip.midY, sort.midY, accuracy: 2, "The sort button is not beside the folders")
        XCTAssertGreaterThan(chip.minY, place.maxY, "The folders lie on the search")
        XCTAssertLessThan(chip.minY, place.maxY + 40, "There is a gap above the folders")
        XCTAssertLessThan(app.buttons["Backup Reminder, Never backed up"].frame.minY, chip.maxY + 40, "There is a gap below the folders")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.75))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -420)), withVelocity: 700, thenHoldForDuration: 0.1)
        picture("use 52 drawer scrolled down")
        XCTAssertEqual(search.frame.minY, place.minY, accuracy: 1, "The search moved")
        XCTAssertEqual(bar.map(\.frame), frames, "The bar changed while the list was scrolled down")
        let up = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4))
        up.press(forDuration: 0.05, thenDragTo: up.withOffset(CGVector(dx: 0, dy: 150)), withVelocity: 500, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1)
        picture("use 53 drawer scrolled up a little")
        XCTAssertEqual(bar.map(\.frame), frames, "The bar changed while the list was scrolled up")
        // By their places, as a finger does it
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "The search cannot be tapped")
        picture("use 54 searching")
    }

    /// A swipe to the right shows the pin, a long one pins at once, and one to the left only closes what is open
    @MainActor func testPinningWithASwipe() {
        start("--light")
        openDrawer()
        // Pinned, it says so after its title
        let chat = { (title: String) in self.app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }
        let chart = chat("Rainfall chart"), laptop = chat("Choosing a laptop")
        let swipe = { (row: XCUIElement, way: Double, speed: Double) in
            let from = row.coordinate(withNormalizedOffset: CGVector(dx: way > 0 ? 0.12 : 0.7, dy: 0.5))
            from.press(forDuration: 0.03, thenDragTo: from.withOffset(CGVector(dx: way, dy: 0)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0.1)
            Thread.sleep(forTimeInterval: 0.8)
        }
        swipe(chart, 80, 300)
        picture("use 57 pin beside a chat")
        XCTAssertTrue(app.buttons["Pin"].exists, "There is no pin")
        swipe(chart, -90, 300)
        XCTAssertFalse(app.buttons["Pin"].exists, "The pin is still there")
        XCTAssertTrue(app.buttons["Statistics"].isHittable, "The swipe closed the list")
        swipe(chart, 80, 300)
        app.buttons["Pin"].tap()
        Thread.sleep(forTimeInterval: 2)
        // The newest of the other chats
        let flag = chat("Photo of a flag")
        XCTAssertLessThan(chart.frame.minY, flag.frame.minY, "The chat was not pinned")
        swipe(laptop, 270, 900)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertLessThan(laptop.frame.minY, flag.frame.minY, "The long swipe did not pin the chat")
        picture("use 58 pinned by swipes")
        swipe(laptop, 270, 900)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertGreaterThan(laptop.frame.minY, flag.frame.minY, "The long swipe did not unpin the chat")
        // An ordinary swipe still closes the list
        swipe(laptop, -250, 900)
        XCTAssertTrue(app.buttons["Conversation list"].isHittable, "The list did not close")
    }

    /// A swipe to the left closes the list, also a short or slow one, on the chat that is open and right after a menu
    @MainActor func testClosingTheListWithASwipe() {
        start("--light")
        openDrawer()
        tap("Choosing a laptop")
        Thread.sleep(forTimeInterval: 1)
        openDrawer()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choosing a laptop'")).firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        for (name, way, speed, closes) in [("long", -250.0, 900.0, true), ("short", -100, 300, true), ("slow", -150, 200, true), ("very slow", -180, 100, true), ("given up", -45, 150, false), ("after a menu", -150, 300, true)] {
            if name == "after a menu" {
                row.press(forDuration: 1)
                XCTAssertTrue(app.buttons["Move to Folder"].waitForExistence(timeout: 5), "There is no menu")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.6)).tap()
            }
            forget("swipe.txt")
            row.press(forDuration: 0.02, thenDragTo: row.withOffset(CGVector(dx: way, dy: 0)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 0.8)
            let notes = (try? String(contentsOf: Self.out.appending(path: "swipe.txt"), encoding: .utf8)) ?? "it was not noticed"
            print("SLIDE \(name): " + notes.replacingOccurrences(of: "\n", with: "; "))
            XCTAssertEqual(app.buttons["Conversation list"].isHittable, closes, "\(name): \(notes)")
            openDrawer()
        }
    }

    /// Only a part of a long message is lifted for its menu, in its own size
    @MainActor func testMenuOfALongMessage() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2)
        for (name, height) in [("end", 0.35), ("low", 0.7)] {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: height)).press(forDuration: 1)
            Thread.sleep(forTimeInterval: 0.6)
            picture("use 59 long message \(name)")
            XCTAssertTrue(app.buttons["Regenerate"].isHittable, "There is no menu")
            XCTAssertTrue(app.buttons["Delete"].isHittable, "The menu is cut off")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(app.buttons["Regenerate"].exists, "The menu stayed")
            picture("use 59 after the menu \(name)")
            app.swipeDown()
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// In a chat that has just begun, what scrolls away gets out of focus below the bar as well
    @MainActor func testBlurInANewChat() {
        start("--dark")
        let box = app.textViews["message"]
        for text in ["First", "Second"] {
            box.tap()
            box.typeText(text)
            tap("Send")
            waitForReply()
            Thread.sleep(forTimeInterval: 2)
        }
        picture("use 66 blur in a new chat")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45)).press(forDuration: 1)
        Thread.sleep(forTimeInterval: 0.6)
        picture("use 67 menu in a new chat")
    }

    /// The bar can be read above whatever is scrolled under it
    @MainActor func testTheBarOverAChat() {
        for scheme in ["light", "dark"] {
            start("--" + scheme)
            openDrawer()
            tap("Everything Markdown can do")
            Thread.sleep(forTimeInterval: 1.5)
            for part in 1...2 {
                picture("bar \(scheme) \(part)")
                app.swipeDown(velocity: .slow)
            }
            app.terminate()
        }
    }

    /// Also in a new chat, which never was at its start
    @MainActor func testTheBarOverANewChat() {
        start("--dark")
        for text in ["First", "Second"] {
            send(text)
            picture("bar new chat \(text)")
        }
    }

    @MainActor private func send(_ text: String) {
        let box = app.textViews["message"]
        box.tap()
        box.typeText(text)
        tap("Send")
        waitForReply()
        Thread.sleep(forTimeInterval: 1)
    }

    /// What is being read stays as it is while the reply goes on below
    @MainActor func testReadingWhileTheReplyGrows() {
        start("--light")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("long reply please")
        tap("Send")
        Thread.sleep(forTimeInterval: 6)
        // A little way up is enough to stop there
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 40)), withVelocity: 150, thenHoldForDuration: 0.3)
        picture("use 68 a little way up")
        Thread.sleep(forTimeInterval: 3)
        picture("use 69 still there")
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        picture("use 70 at the top")
        Thread.sleep(forTimeInterval: 12)
        picture("use 71 at the top later")
        XCTAssertTrue(app.buttons["Stop"].exists, "The reply was over too soon")
    }

    /// Folders by company, closed at first, with clean names
    @MainActor func testModelFolders() {
        start("--light")
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch
        button.tap()
        let google = app.buttons["Google"].firstMatch
        XCTAssertTrue(google.waitForExistence(timeout: 5), "There is no folder")
        Thread.sleep(forTimeInterval: 1)
        picture("use 63 model folders")
        // The best known companies first, then the alphabet
        let companies = ["OpenAI", "Anthropic", "Google", "xAI", "Meta", "Cohere", "DeepSeek"], places = companies.map { app.buttons[$0].firstMatch }.filter(\.exists).map(\.frame.minY)
        // The list only makes the rows near the screen
        XCTAssertGreaterThan(places.count, 4)
        XCTAssertEqual(places, places.sorted(), "The companies are in the wrong order")
        XCTAssertFalse(app.staticTexts["Gemini (Pro)"].exists, "A folder is open")
        google.tap()
        XCTAssertTrue(app.staticTexts["Gemini (Pro)"].waitForExistence(timeout: 3))
        app.buttons["Favourites"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        picture("use 64 open folders")
        XCTAssertEqual(app.staticTexts.matching(identifier: "Gemini (Pro)").count, 2)
        // Pulled up, the sheet fills the screen
        let search = app.textFields["Search"].firstMatch, low = search.frame.minY
        let title = app.staticTexts["Select Model"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        title.press(forDuration: 0.05, thenDragTo: title.withOffset(CGVector(dx: 0, dy: -300)), withVelocity: 700, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1)
        picture("use 64b models on the whole screen")
        XCTAssertLessThan(search.frame.minY, low - 100, "The sheet did not grow")
        search.tap()
        search.typeText("openai")
        XCTAssertTrue(app.staticTexts["GPT 5"].waitForExistence(timeout: 3), "The search does not open folders")
        picture("use 65 searching models")
        app.staticTexts["GPT 5"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Chat Model: GPT 5"].waitForExistence(timeout: 5), "The model was not chosen")
    }

    /// Set in the sheet with the models as well, but not for a model that cannot think
    @MainActor func testThinkingInTheSheet() {
        start("--light")
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch
        button.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Thinking'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "There is no row for thinking")
        row.tap()
        app.buttons["Low"].tap()
        Thread.sleep(forTimeInterval: 1)
        picture("use 68 thinking in the sheet")
        // The strength stays, whichever model is chosen
        app.buttons["Google"].firstMatch.tap()
        app.staticTexts["Gemini (Pro)"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Chat Model: Gemini (Pro)' AND value CONTAINS 'Low'")).firstMatch.waitForExistence(timeout: 5))
        button.tap()
        tap("Cohere")
        tap("Command A")
        XCTAssertTrue(app.buttons["Chat Model: Command A"].waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Not for this model' OR value CONTAINS 'Not for this model'")).firstMatch.waitForExistence(timeout: 5))
        picture("use 69 a model that cannot think")
    }

    /// Grey in the sheet, and an alert in place of a message that nobody would answer
    @MainActor func testAnOfflineModel() {
        start("--light", "--offline")
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch
        button.tap()
        let company = app.buttons["xAI"].firstMatch
        XCTAssertTrue(company.waitForExistence(timeout: 5))
        company.tap()
        XCTAssertTrue(app.staticTexts["Offline"].waitForExistence(timeout: 5), "The model that is offline does not say so")
        picture("use 66 an offline model")
        app.staticTexts["Grok 4"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.staticTexts["Select Model"].exists, "A model that is offline can be chosen")
        app.swipeDown(velocity: .fast)
        let box = app.textViews["message"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        box.tap()
        box.typeText("Are you there")
        tap("Send")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Nothing says that the model is offline")
        picture("use 67 offline alert")
        XCTAssertTrue(alert.label.hasSuffix("Is Offline"), alert.label)
        alert.buttons["Choose Model"].tap()
        let other = app.buttons["OpenAI"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 5), "The models did not open")
        other.tap()
        app.staticTexts["GPT 5"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Chat Model: GPT 5"].waitForExistence(timeout: 5))
        XCTAssertEqual(box.value as? String, "Are you there", "The message is gone from the text field")
        tap("Send")
        waitForReply()
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    /// The text is selected inside its bubble, and a tap elsewhere ends that
    @MainActor func testSelectingInABubble() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2)
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        Thread.sleep(forTimeInterval: 2)
        picture("use 60 before selecting")
        let fields = app.textViews.count
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).press(forDuration: 1)
        app.buttons["Select and Copy"].tap()
        picture("use 61 selecting in the bubble")
        XCTAssertGreaterThan(app.textViews.count, fields, "No text can be selected")
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Copy'")).firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 3), "There is no menu for the selection")
        app.textViews["message"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(app.textViews.count, fields, "The message is still as it was for selecting")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1)
        picture("use 62 after selecting")
    }

    /// Held, a paragraph goes into the message box. Tapped twice, it can be selected, and quoted from there.
    @MainActor func testQuoting() {
        start("--light")
        openDrawer()
        tap("Rainfall chart")
        let reply = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Leeds is wetter'")), remove = app.buttons["Remove Quote"]
        XCTAssertTrue(reply.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        reply.firstMatch.press(forDuration: 1)
        picture("use 63 menu with quote")
        app.buttons["Quote"].tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "There is no quote")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard did not open")
        picture("use 64 quote in the box")
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 3), "The quote stayed")
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        let fields = app.textViews.count
        reply.firstMatch.doubleTap()
        let quote = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Quote'")).firstMatch
        XCTAssertTrue(quote.waitForExistence(timeout: 5), "The selected text cannot be quoted")
        XCTAssertGreaterThan(app.textViews.count, fields, "Nothing is selected")
        picture("use 65 tapped twice")
        quote.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "The selected text was not quoted")
        app.textViews["message"].typeText("By how much?")
        tap("Send")
        waitForReply()
        XCTAssertFalse(remove.exists, "The quote was not sent")
        app.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertGreaterThan(reply.count, 1, "The quote is not in the message")
        picture("use 66 sent with a quote")
    }

    @MainActor func testCopyingATable() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2)
        let copy = app.buttons["Copy Table"]
        for _ in 0..<5 where !(copy.exists && copy.isHittable) { app.swipeDown(velocity: .slow) }
        // The diagram below it moves it once it is there
        for _ in 0..<30 {
            let was = copy.frame
            Thread.sleep(forTimeInterval: 3)
            if copy.frame == was, !app.activityIndicators.firstMatch.exists { break }
        }
        picture("use 67 table")
        forget("table.txt")
        copy.tap()
        XCTAssertEqual(written("table.txt"), "City\tPeople\tArea\nLeeds\t812,000\t552 km²\nYork\t202,800\t272 km²")
    }

    /// A chat opens where it was being read, also after the app was closed
    @MainActor func testRememberingThePlace() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 3)
        app.swipeDown(velocity: .slow)
        Thread.sleep(forTimeInterval: 2)
        let mark = app.staticTexts["Leeds"].firstMatch
        let was = mark.frame.minY
        picture("use 68 being read")
        openDrawer()
        tap("Choosing a laptop")
        Thread.sleep(forTimeInterval: 1)
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 3)
        picture("use 69 opened again")
        XCTAssertEqual(mark.frame.minY, was, accuracy: 4, "It opened somewhere else")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.terminate()
        start("--light", "--keep")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 3)
        picture("use 70 after a restart")
        XCTAssertEqual(mark.frame.minY, was, accuracy: 4, "It opened somewhere else after a restart")
    }

    /// A reply that came while another chat was open is shown from its start
    @MainActor func testOpeningAtANewReply() {
        start("--light")
        openDrawer()
        tap("Rainfall chart")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("A brief long reply")
        tap("Send")
        openDrawer()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rainfall chart'")).firstMatch
        tap("Choosing a laptop")
        Thread.sleep(forTimeInterval: 1)
        openDrawer()
        for _ in 0..<60 where !row.label.contains("New Reply") { Thread.sleep(forTimeInterval: 1) }
        picture("use 72 unread")
        XCTAssertTrue(row.label.contains("New Reply"), "Nothing marks the new reply: \(row.label)")
        row.tap()
        Thread.sleep(forTimeInterval: 2)
        picture("use 71 new reply")
        let title = app.staticTexts["Part 1: how bread rises"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(title.frame.minY, 80, "Its start is above the screen")
        XCTAssertLessThan(title.frame.minY, 300, "It is not at the top")
        openDrawer()
        XCTAssertFalse(row.label.contains("New Reply"), "It is still marked")
    }

    /// The bar over the chat belongs to its assistant
    @MainActor func testTheHeaderOpensTheAssistant() {
        start("--light")
        app.navigationBars.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Default Assistant'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Instructions"].waitForExistence(timeout: 5), "The settings did not open")
        picture("use 55 assistant from the header")
        back()
        Thread.sleep(forTimeInterval: 1)
    }

    @MainActor func testSearchFiltersTheDrawer() {
        start("--dark")
        openDrawer()
        XCTAssertTrue(app.buttons["Rainfall chart"].waitForExistence(timeout: 5))
        app.textFields["search"].tap()
        app.typeText("rainfall")
        Thread.sleep(forTimeInterval: 1)
        picture("use 13 search")
        let chart = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rainfall chart'")).firstMatch
        XCTAssertTrue(chart.exists)
        XCTAssertFalse(app.buttons["Choosing a laptop"].exists)
        tap("Clear")
        XCTAssertTrue(app.buttons["Choosing a laptop"].waitForExistence(timeout: 5))
        app.buttons["Rainfall chart"].press(forDuration: 1)
        picture("use 14 menu of a chat")
        tap("Select")
        picture("use 15 selection")
        tap("Exit selection")
    }

    /// A plain sheet of iOS: it follows the finger, springs back after a short pull, and the bar stays as it is
    @MainActor func testAssistantPanel() {
        start("--dark")
        openDrawer()
        let button = app.buttons["assistant"].firstMatch, title = app.navigationBars["Assistants"].staticTexts["Assistants"]
        let middle = CGVector(dx: 0.5, dy: 0.5)
        button.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5), "The sheet did not open")
        picture("use 17 panel")
        XCTAssertTrue(app.buttons["Statistics"].exists, "The bar changed")
        // Pulled down a little, slowly, and let go: it goes back up
        for way in [30.0, 60] where title.exists {
            let from = title.coordinate(withNormalizedOffset: middle)
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: way)), withVelocity: 60, thenHoldForDuration: 0.5)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(title.exists, "The sheet went away after \(way) points")
        }
        // On the list as well, as it is at its start. From the row above, as iOS lets a short pull spring back on a slow Mac.
        app.buttons["Sample Assistant"].firstMatch.coordinate(withNormalizedOffset: middle).withOffset(CGVector(dx: 0, dy: -64))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)), withVelocity: 900, thenHoldForDuration: 0)
        XCTAssertTrue(title.waitForNonExistence(timeout: 4), "The sheet did not close")
        XCTAssertTrue(button.isHittable)
        picture("use 16 panel closed")
        tap("Statistics")
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 5), "Statistics cannot be tapped")
        back()
        Thread.sleep(forTimeInterval: 1.5)
        // Holding a row leads to the settings of that assistant
        button.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        // Its picture is an emoji, which is a part of the name of the row
        app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Cook'")).firstMatch.press(forDuration: 1)
        tap("Assistant Settings")
        XCTAssertTrue(app.navigationBars["Cook"].waitForExistence(timeout: 5), "The settings of the assistant did not open")
        back()
        Thread.sleep(forTimeInterval: 1.5)
        // A tap chooses
        button.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.buttons["Sample Assistant"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 4), "The sheet did not close after the choice")
        picture("use 17b assistant chosen")
        XCTAssertTrue(button.label.hasPrefix("Sample Assistant"), "The assistant is still \(button.label)")
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5), "Settings cannot be tapped after the choice")
    }

    /// Pulled up, the sheet fills the screen, with a short list and with one that is longer than the screen
    @MainActor private func pullUpAssistants(_ last: String, _ arguments: String...) {
        start(arguments)
        openDrawer()
        app.buttons["assistant"].firstMatch.tap()
        let title = app.navigationBars["Assistants"].staticTexts["Assistants"], screen = app.frame.height
        XCTAssertTrue(title.waitForExistence(timeout: 5), "The sheet did not open")
        Thread.sleep(forTimeInterval: 1)
        let row = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", last)).firstMatch
        let opened = title.frame.midY
        print("PLACE assistants \(last): opened \(opened), last row \(row.exists ? row.frame.maxY : -1) of \(screen)")
        XCTAssertGreaterThan(opened, screen * 0.2, "It opened over the whole screen")
        XCTAssertLessThan(opened, screen * (arguments.contains("--crowd") ? 0.35 : 0.7), "It opened as a strip")
        picture("use 17c \(last) opened")
        func pull(_ way: Double) {
            let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: way)), withVelocity: 600, thenHoldForDuration: 0.3)
            Thread.sleep(forTimeInterval: 1)
        }
        pull(90 - opened)
        print("PLACE assistants \(last): pulled up \(title.frame.midY)")
        XCTAssertLessThan(title.frame.midY, 130, "It does not fill the screen")
        picture("use 17d \(last) pulled up")
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable, "\(last) cannot be reached")
        XCTAssertLessThan(row.frame.maxY, screen - 20, "\(last) is cut off")
        // And back to the height it had
        pull(opened - title.frame.midY)
        print("PLACE assistants \(last): back at \(title.exists ? title.frame.midY : -1)")
        XCTAssertTrue(title.exists, "It closed instead of going back")
        XCTAssertEqual(title.frame.midY, opened, accuracy: 4, "It did not go back to its height")
    }

    @MainActor func testPullingUpAFewAssistants() { pullUpAssistants("Cook", "--dark") }
    @MainActor func testPullingUpManyAssistants() { pullUpAssistants("Helper 20", "--light", "--crowd") }

    @MainActor private func boxRows(_ kind: String) -> [[Int]] {
        let rows = (written("box.txt") ?? "").split(separator: "\n").filter { $0.hasPrefix(kind) }.map { $0.split(separator: " ").compactMap { Int($0) } }
        print("BOX \(kind): \(rows)")
        return rows.filter { $0.count == 2 }
    }

    /// Swiping the box up lifts it, and the keyboard follows. On the chat the same swipe does nothing.
    @MainActor func testSwipingUpOpensTheKeyboard() {
        start("--light")
        let chat = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        chat.press(forDuration: 0.05, thenDragTo: chat.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: 500, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "A swipe on the chat opened the keyboard")
        for (name, short) in [("short", true), ("long", false)] {
            forget("box.txt")
            let from = app.textViews["message"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: short ? -60 : -220)), withVelocity: 200, thenHoldForDuration: 0.4)
            let rows = boxRows("lift")
            guard let first = rows.first, rows.count > 5 else { return XCTFail("\(name): the swipe did not start") }
            // Until the keyboard comes the box is as far from its place as the finger
            let gaps = rows.filter { first[0] - $0[0] < 60 }.map { abs(($0[1] - first[1]) - ($0[0] - first[0])) }
            XCTAssertLessThan(gaps.max() ?? 999, 16, "\(name): the box is not under the finger")
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertEqual(app.keyboards.firstMatch.exists, !short, "\(name): the keyboard")
            picture("use 18 \(name) swipe up")
        }
    }

    /// One sweep from the bottom, however long, goes to the keyboard and no further. The next one makes the text field taller.
    @MainActor func testASweepStopsAtTheKeyboard() {
        start("--light")
        let box = app.textViews["message"], normal = box.frame.height
        let handle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Make the text field'")).firstMatch
        XCTAssertFalse(handle.exists, "The line is there without the keyboard")
        forget("box.txt")
        let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -540)), withVelocity: 500, thenHoldForDuration: 0.2)
        XCTAssertGreaterThan(boxRows("lift").count, 5, "The swipe did not start")
        Thread.sleep(forTimeInterval: 2)
        picture("use 18b one long sweep")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists, "The keyboard did not open")
        XCTAssertEqual(box.frame.height, normal, accuracy: 3, "One sweep made the text field taller")
        XCTAssertTrue(box.frame.maxY < keyboard.frame.minY && box.frame.maxY > keyboard.frame.minY - 120, "The text field is not on the keyboard")
        XCTAssertTrue(handle.exists, "The line is missing on the keyboard")
        stretch(box, by: 200)
        picture("use 18c the second sweep")
        XCTAssertGreaterThan(box.frame.height, normal + 150, "The second sweep did not make the text field taller")
        XCTAssertGreaterThan(box.frame.minY, app.navigationBars.firstMatch.frame.maxY)
        XCTAssertLessThan(box.frame.maxY, keyboard.frame.minY)
        XCTAssertTrue(handle.exists, "The line is missing on the tall text field")
        box.typeText("Typed after two sweeps")
        XCTAssertEqual(box.value as? String, "Typed after two sweeps")
        // Small again, and then down with the keyboard
        for (name, way) in [("small", 200.0), ("closed", 330)] {
            let top = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3))
            top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: way)), withVelocity: 400, thenHoldForDuration: 0.1)
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertEqual(box.frame.height, normal, accuracy: 3, "\(name): the height")
            XCTAssertEqual(keyboard.exists, name == "small", "\(name): the keyboard")
            XCTAssertEqual(handle.exists, name == "small", "\(name): the line")
        }
        picture("use 18d after both")
    }

    /// The bar stays as it is in the middle of a swipe back, with a large title and a small one
    @MainActor func testBarsWhileSwipingBack() {
        start("--light")
        openDrawer()
        tap("Settings")
        for (page, isDeep) in [("Settings", false), ("Appearance", true)] {
            if isDeep { tap(page) }
            XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 5))
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.6))
            // Given up after a third of the way
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)), withVelocity: 200, thenHoldForDuration: 0.6)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(app.navigationBars[page].exists, "\(page) should have stayed")
            XCTAssertTrue(app.navigationBars.buttons["BackButton"].isHittable)
            picture("use 28 after a swipe back from \(page)")
        }
        back()
        Thread.sleep(forTimeInterval: 0.8)
        // From the middle of the page
        let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        middle.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.6)), withVelocity: 1200, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["Statistics"].waitForExistence(timeout: 5), "The swipe did not go back")
        tap("Statistics")
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 5), "Nothing answers after the swipe")
        back()
    }

    /// The end of the chat stays on the box while that is lifted and pulled down
    @MainActor func testTheChatMovesWithTheBox() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        let box = app.textViews["message"], low = box.frame.minY
        for (name, way) in [("up", -200.0), ("down", 330)] {
            forget("link.txt")
            forget("work.txt")
            let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: way)), withVelocity: 400, thenHoldForDuration: 0.1)
            Thread.sleep(forTimeInterval: 2)
            let rows = (written("link.txt") ?? "").split(separator: "\n").map { $0.split(separator: " ").compactMap { Int($0) } }.filter { $0.count == 2 }
            print("LINK \(name): \(rows)")
            XCTAssertGreaterThan(rows.count, 5, "\(name): the chat did not move")
            if name == "up" { checkKeyboard(low) }
            XCTAssertLessThanOrEqual(rows.map { abs($0[1]) }.max() ?? 99, 3, "\(name): the end of the chat left the box")
            print("WORK \(name): \(written("work.txt") ?? "nothing")")
            picture("use 27 chat with the box \(name)")
        }
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    /// However often the box goes up and down, the chat comes back to the same point: a long one, a short one, and one that is scrolled up
    @MainActor func testTheBoxLeavesTheChatInPlace() {
        start("--light")
        for (chat, scrolls) in [("Everything Markdown can do", false), ("Choosing a laptop", false), ("Everything Markdown can do", true)] {
            openDrawer()
            tap(chat)
            Thread.sleep(forTimeInterval: 1.5)
            if scrolls { app.swipeDown(velocity: .slow) }
            Thread.sleep(forTimeInterval: 1.5)
            guard let text = app.staticTexts.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.minY > 130 && $0.frame.maxY < 600 }) else { return XCTFail("\(chat): no text") }
            let words = text.label, place = text.frame.minY, box = app.textViews["message"], low = box.frame.minY
            var places: [Double] = []
            for _ in 0..<3 {
                for way in [-230.0, 330] {
                    let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
                    from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: way)), withVelocity: 600, thenHoldForDuration: 0.05)
                    Thread.sleep(forTimeInterval: 1.6)
                }
                let now = app.staticTexts.matching(NSPredicate(format: "label == %@", words)).allElementsBoundByIndex.map { Double($0.frame.minY) }
                places.append(now.min { abs($0 - place) < abs($1 - place) } ?? -999)
            }
            print("PLACE \(chat) \(scrolls ? "scrolled up" : ""): \(place) then \(places), box \(low) then \(box.frame.minY)")
            XCTAssertLessThanOrEqual(places.map { abs($0 - place) }.max() ?? 999, 1, "\(chat): the chat moved")
        }
    }

    /// Texts are green, and dark mode can be grey
    @MainActor func testOtherColours() {
        start("--dark", "--grey", "--sms")
        openDrawer()
        picture("use 40 grey drawer")
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1)
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        picture("use 41 grey chat")
        openDrawer()
        tap("Settings")
        tap("Appearance")
        picture("use 42 grey settings")
    }

    /// The bar of the thinking stays under the finger when it opens and when it closes, and what is above it does not move for a single frame
    @MainActor func testThinkingOpensDownwards() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.buttons["Scroll to bottom"].exists, "The arrow is there at the end of the chat")
        let bars = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Thought for'"))
        for _ in 0..<8 where !bars.allElementsBoundByIndex.contains(where: { $0.isHittable && $0.frame.minY > 160 && $0.frame.maxY < 560 }) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 220)), withVelocity: 500, thenHoldForDuration: 0.2)
        }
        guard let bar = bars.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.minY > 160 && $0.frame.maxY < 560 }) else { return XCTFail("No thinking found") }
        let place = bar.frame.minY
        for name in ["opened", "closed"] {
            forget("stay.txt")
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: place + 20)).tap()
            // How many things were looked at, in how many frames, and the furthest that any of them moved
            let moved = (written("stay.txt") ?? "").split(separator: " ").compactMap { Double($0) }
            print("PLACE thinking \(name): \(moved)")
            XCTAssertTrue(moved.count == 3 && moved[0] > 0 && moved[1] > 5, "\(name): nothing was measured")
            XCTAssertLessThan(moved.last ?? 999, 2, "\(name): the chat jumped")
            Thread.sleep(forTimeInterval: 1.2)
            picture("use 29 thinking \(name)")
            XCTAssertTrue(bars.allElementsBoundByIndex.contains { abs($0.frame.minY - place) < 3 }, "\(name): the bar moved away")
        }
    }

    /// Scrolling up takes the keyboard and the box down, from anywhere in the chat
    /// The box has to lie on the keyboard, and the end of the chat on the box
    @MainActor private func checkKeyboard(_ low: Double, line: UInt = #line) {
        let keyboard = app.keyboards.firstMatch, top = keyboard.exists ? keyboard.frame.minY : -1, box = app.textViews["message"].frame
        let stats = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'tok/s'")).allElementsBoundByIndex.last?.frame.maxY ?? -1
        print("BOX with the keyboard: keyboard \(top), box \(box.minY) was \(low), end of the chat \(stats)")
        if !(top > 0 && box.minY < top - 60 && box.minY > top - 220 && stats > box.minY - 60 && stats < box.minY) {
            print("DIARY " + (written("diary.txt") ?? "empty").replacingOccurrences(of: "\n", with: "\nDIARY "))
            picture("use 30 wrong place")
            XCTFail("The box or the chat is not on the keyboard", line: line)
        }
    }

    /// Opened by a tap, the chat goes up with the box and comes back to the same point
    @MainActor func testTappingTheBoxKeepsThePlace() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2)
        let box = app.textViews["message"], low = box.frame.minY
        let end = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'tok/s'"))
        let place = end.allElementsBoundByIndex.last?.frame.minY ?? 0
        for round in 1...4 {
            forget("diary.txt")
            box.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20))
            Thread.sleep(forTimeInterval: 3)
            checkKeyboard(low)
            if round == 1 { picture("use 32 opened by a tap") }
            let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 330)), withVelocity: 600, thenHoldForDuration: 0.05)
            Thread.sleep(forTimeInterval: 1.6)
            let now = end.allElementsBoundByIndex.last?.frame.minY ?? 0
            print("PLACE after tap \(round): \(place) then \(now), box \(low) then \(box.frame.minY)")
            XCTAssertEqual(now, place, accuracy: 1)
            XCTAssertEqual(box.frame.minY, low, accuracy: 1)
        }
    }

    @MainActor func testScrollingClosesTheKeyboard() {
        start("--light")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2)
        let box = app.textViews["message"]
        let low = box.frame.minY
        box.tap()
        // The first keyboard of a simulator takes its time
        guard app.keyboards.firstMatch.waitForExistence(timeout: 30) else {
            print("DIARY " + (written("diary.txt") ?? "empty").replacingOccurrences(of: "\n", with: "\nDIARY "))
            picture("use 30 no keyboard")
            return XCTFail("A tap did not open the keyboard")
        }
        Thread.sleep(forTimeInterval: 4)
        checkKeyboard(low)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.buttons["Scroll to bottom"].exists, "The arrow is there with the keyboard")
        picture("use 30 keyboard")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 230)), withVelocity: 400, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard stayed")
        XCTAssertEqual(box.frame.minY, low, accuracy: 3)
        picture("use 31 after scrolling")
    }

    @MainActor func testStretchingTheMessageBox() {
        start("--dark")
        openDrawer()
        tap("Everything Markdown can do")
        let box = app.textViews["message"]
        box.tap()
        box.typeText("A longer message")
        let normal = box.frame.height
        stretch(box, by: 150)
        let grown = boxRows("lift")
        if let first = grown.first, grown.count > 2 {
            // A slow simulator draws few pictures on the way, so only the end counts
            let gaps = grown.suffix(1).map { abs(($0[1] - first[1]) - ($0[0] - first[0])) }
            XCTAssertLessThan(gaps.max() ?? 999, 16, "The box is not under the finger")
        } else { XCTFail("The swipe up did not start") }
        picture("use 19 stretched box")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Select All'")).firstMatch.exists, "The swipe opened the menu for text")
        XCTAssertGreaterThan(box.frame.height, normal + 150)
        print("PLACE of the stretched box: \(box.frame), bar \(app.navigationBars.firstMatch.frame)")
        XCTAssertGreaterThan(box.frame.minY, app.navigationBars.firstMatch.frame.maxY)
        forget("box.txt")
        let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 160)), withVelocity: 300, thenHoldForDuration: 0.1)
        let rows = boxRows("shrink")
        XCTAssertGreaterThan(rows.count, 5)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(box.frame.height, normal, accuracy: 3)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard should stay")
        picture("use 20 small box again")
        // A little way up and back leaves it small
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -30)), withVelocity: 100, thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(box.frame.height, normal, accuracy: 3)
        // More text than fits, which is scrolled to its end while typing
        box.typeText(String(repeating: " and quite a few more words", count: 12))
        let full = box.frame.height
        stretch(box, by: 150)
        XCTAssertGreaterThan(box.frame.height, full + 80, "Long text did not let the box grow")
        picture("use 20b stretched with long text")
    }

    /// Pulls the open message box up
    @MainActor private func stretch(_ box: XCUIElement, by distance: Double) {
        forget("box.txt")
        let from = box.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -distance)), withVelocity: 300, thenHoldForDuration: 0.1)
        Thread.sleep(forTimeInterval: 1)
    }

    /// Swiping the list open, from the edge too, must never lock the app
    @MainActor func testSwipesDoNotLockTheApp() {
        start("--light")
        Thread.sleep(forTimeInterval: 2)
        for (name, x) in [("edge", 0.005), ("near the edge", 0.05), ("middle", 0.4), ("edge again", 0.005)] {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
                .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x + 0.55, dy: 0.5)), withVelocity: 900, thenHoldForDuration: 0)
            Thread.sleep(forTimeInterval: 0.8)
            if !app.buttons["Statistics"].waitForExistence(timeout: 2) {
                // Once can be the simulator, twice is a lock
                print("SLIDE \(name): the first swipe did not open the list")
                app.swipeRight()
                Thread.sleep(forTimeInterval: 0.8)
            }
            app.buttons["Statistics"].tap()
            guard app.navigationBars["Statistics"].waitForExistence(timeout: 5) else { return XCTFail("\(name): the list does not answer") }
            back()
            Thread.sleep(forTimeInterval: 0.8)
            let button = app.buttons.matching(NSPredicate(format: "label == 'Default Assistant'")).firstMatch
            button.tap()
            XCTAssertTrue(app.staticTexts["Assistants"].waitForExistence(timeout: 5), "\(name): no assistants")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.15)).tap()
            Thread.sleep(forTimeInterval: 0.8)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.8)
            XCTAssertTrue(app.buttons["Conversation list"].isHittable, "\(name): the chat did not come back")
        }
        picture("use 26 after many swipes")
        // A fast flick stops exactly where the list is open
        forget("slide.txt")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)), withVelocity: 2500, thenHoldForDuration: 0)
        let places = (written("slide.txt") ?? "").split(separator: " ").compactMap { $0.split(separator: ":").last.flatMap { Int($0) } }
        print("SLIDE open: \(places)")
        XCTAssertGreaterThan(places.count, 5)
        XCTAssertLessThanOrEqual(places.max() ?? 999, places.last ?? 0, "The screen went past its end")
    }

    @MainActor func testUndoAndDrafts() {
        start("--light")
        openDrawer()
        let chat = app.buttons["Choosing a laptop"]
        XCTAssertTrue(chat.waitForExistence(timeout: 5))
        chat.press(forDuration: 1)
        tap("Delete")
        XCTAssertTrue(app.staticTexts["Chat deleted"].waitForExistence(timeout: 3))
        XCTAssertFalse(chat.exists)
        picture("use 21 undo")
        app.buttons["Undo"].tap()
        XCTAssertTrue(chat.waitForExistence(timeout: 3))
        chat.tap()
        let box = app.textViews["message"]
        box.tap()
        box.typeText("Half a thou")
        Thread.sleep(forTimeInterval: 2.5)
        app.terminate()
        start("--light", "--keep")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(app.textViews["message"].value as? String, "Half a thou")
        picture("use 22 draft after a restart")
    }

    /// Up in the chat there is an arrow back to its end, and a pull to the left shows the times
    @MainActor func testArrowAndTimes() {
        start("--dark")
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 2)
        let arrow = app.buttons["Scroll to bottom"]
        XCTAssertFalse(arrow.exists)
        app.swipeDown()
        app.swipeDown()
        XCTAssertTrue(arrow.waitForExistence(timeout: 3))
        picture("use 23 arrow")
        arrow.tap()
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertFalse(arrow.exists)
        picture("use 24 at the end again")
        // Also while the chat still rolls
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        arrow.tap()
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertFalse(arrow.exists, "The arrow did nothing while the chat was moving")
        openDrawer()
        tap("Choosing a laptop")
        Thread.sleep(forTimeInterval: 1)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.35))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -110, dy: 0)), withVelocity: 200, thenHoldForDuration: 0.2)
        picture("use 25 after the times")
        // Also in the middle of a message that is longer than the screen
        openDrawer()
        tap("Everything Markdown can do")
        Thread.sleep(forTimeInterval: 1)
        app.swipeDown()
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -200, dy: 0)), withVelocity: 200, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["Conversation list"].isHittable)
    }

    /// One is due at the start and lands in the folder
    @MainActor func testAutomaticBackup() {
        start("--light", "--autobackup")
        let folder = Self.out.appending(path: "backups").path
        for _ in 0..<40 where (try? FileManager.default.contentsOfDirectory(atPath: folder))?.isEmpty != false { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: folder))?.filter { $0.hasSuffix(".zip") }.count, 1, "There is no backup in the folder")
        openDrawer()
        XCTAssertFalse(app.staticTexts["Automatic Backup Failed"].exists)
        tap("Settings")
        tap("Backup")
        tap("Automatic Backup")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Folder' AND label CONTAINS 'backups'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "The folder is not shown")
        picture("backup 1 automatic")
        app.switches["Delete Old Backups"].switches.firstMatch.tap()
        XCTAssertTrue(app.sliders["Keep"].waitForExistence(timeout: 5))
        picture("backup 2 keeping some")
    }

    /// Without its folder it says so in the list of chats, and nothing is lost
    @MainActor func testAutomaticBackupWithoutItsFolder() {
        start("--light", "--autobackup", "--gone")
        openDrawer()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Automatic Backup Failed'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 15), "The backup failed in silence")
        picture("backup 3 failed")
        card.tap()
        XCTAssertTrue(app.buttons["Try Again"].waitForExistence(timeout: 5))
        picture("backup 4 the page after a failure")
    }

    @MainActor func testBackupsRestore() {
        forget("backup.txt")
        start("--light", "--backup")
        XCTAssertEqual(written("backup.txt"), "own true\nandroid true")
        openDrawer()
        picture("use 10 drawer after an Android backup")
    }

    /// Pulls the message box down with the keyboard and compares the way of the finger with that of the box
    @MainActor private func pull(from element: XCUIElement, _ name: String) {
        forget("pull.txt")
        let box = app.textViews["message"]
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 1.5)
        let from = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 260)), withVelocity: 250, thenHoldForDuration: 0.3)
        let rows = (written("pull.txt") ?? "").split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }
        print("PULL \(name): " + rows.map { "\($0)" }.joined(separator: " "))
        print("DIARY " + (written("diary.txt") ?? "empty").replacingOccurrences(of: "\n", with: "\nDIARY "))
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
        pull(from: app.textViews["message"], "text")
        picture("pull 1 closed")
        pull(from: modelPill, "model")
        XCTAssertFalse(app.staticTexts["Select Model"].exists || app.buttons["XHigh"].exists, "The swipe also pressed the button")
        pull(from: plus, "plus")
        XCTAssertFalse(app.buttons["Compress History"].exists, "The swipe also pressed the button")
    }

    @MainActor private var modelPill: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch }
    @MainActor private var plus: XCUIElement { app.buttons.matching(identifier: "More options").allElementsBoundByIndex.last { $0.isHittable && $0.frame.minY > 300 } ?? app.buttons["More options"].firstMatch }

    /// The box can be swiped up from its buttons as well, which do nothing then
    @MainActor func testSwipingUpFromTheButtons() {
        for (name, element) in [("model", { self.modelPill }), ("plus", { self.plus })] {
            start("--light")
            let from = element().coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)), withVelocity: 300, thenHoldForDuration: 0.1)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "\(name): the keyboard did not open")
            print("DIARY " + (written("diary.txt") ?? "empty").replacingOccurrences(of: "\n", with: "\nDIARY "))
            XCTAssertFalse(app.staticTexts["Select Model"].exists || app.buttons["XHigh"].exists || app.buttons["Compress History"].exists, "\(name): the swipe also pressed the button")
            picture("use 18 swipe up from \(name)")
        }
    }

    @MainActor func testSafeMode() {
        app = XCUIApplication()
        app.launchArguments = ["--safe"]
        app.launch()
        XCTAssertTrue(app.buttons["Enter App"].waitForExistence(timeout: 20))
        picture("use 9 safe mode")
        app.buttons["Enter App"].tap()
        // Without the demo there is nothing in the app, so it welcomes
        XCTAssertTrue(app.buttons["Get Started"].waitForExistence(timeout: 20))
    }
}
