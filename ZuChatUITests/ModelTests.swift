import XCTest

/// The sheet that chooses a model
final class ModelTests: Walk {
    @MainActor private var pill: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch }
    @MainActor private var title: XCUIElement { app.staticTexts["Select Model"] }

    @MainActor private func open(_ arguments: String...) {
        start(arguments)
        pill.tap()
        XCTAssertTrue(app.buttons["Claude"].waitForExistence(timeout: 10), "There are no companies")
        Thread.sleep(forTimeInterval: 1)
    }

    /// A model is a button with its name; its price is the value
    @MainActor private func model(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }

    @MainActor func testCompaniesAndTheirModels() {
        open("--light")
        picture("models 1 light")
        XCTAssertTrue(app.staticTexts["Balance $12.42"].waitForExistence(timeout: 5), "The balance is missing")
        // Four in a row, in this order
        let names = ["Claude", "OpenAI", "Gemini", "DeepSeek", "Qwen", "Mistral", "Grok", "Meta"], frames = names.map { app.buttons[$0].firstMatch.frame }
        for (place, frame) in frames.enumerated() {
            XCTAssertEqual(frame.minY, frames[place / 4 * 4].minY, accuracy: 1, "\(names[place]) is in another row")
            if place % 4 > 0 { XCTAssertGreaterThan(frame.minX, frames[place - 1].maxX - 1, "\(names[place]) is in the wrong order") }
            XCTAssertGreaterThan(min(frame.width, frame.height), 44)
        }
        XCTAssertGreaterThan(frames[4].minY, frames[0].maxY)
        // It opens where the model in use is
        XCTAssertTrue(app.buttons["Claude"].firstMatch.isSelected)
        XCTAssertTrue(model("Sonnet").isSelected && !model("Haiku").isSelected)
        XCTAssertEqual(model("Haiku").value as? String, "Price 3 of 5")
        XCTAssertEqual(model("Haiku").frame.height, 52, accuracy: 1)

        app.buttons["Gemini"].firstMatch.tap()
        XCTAssertTrue(model("Pro").waitForExistence(timeout: 3))
        XCTAssertFalse(model("Sonnet").exists, "The models of two companies are there")
        XCTAssertTrue(app.buttons["Gemini"].firstMatch.isSelected && !app.buttons["Claude"].firstMatch.isSelected)
        XCTAssertFalse(app.buttons["Favourite"].exists, "Something is open under a model that is not chosen")
        model("Pro").tap()
        XCTAssertTrue(app.buttons["Favourite"].waitForExistence(timeout: 3), "Nothing opened under the chosen model")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(title.exists && model("Pro").isSelected, "Choosing closed the sheet")
        for ability in ["Pictures", "Tools", "Thinking"] { XCTAssertTrue(app.staticTexts[ability].exists, "\(ability) is missing") }
        picture("models 2 another company")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Chat Model: Gemini (Pro)"].waitForExistence(timeout: 5), "The model was not chosen")
    }

    /// Set under the chosen model, but not for a model that cannot think
    @MainActor func testThinkingInTheSheet() {
        open("--light")
        let strength = app.buttons["Thinking strength"].firstMatch
        XCTAssertTrue(strength.waitForExistence(timeout: 5), "There is no row for thinking")
        XCTAssertEqual(strength.value as? String, "Auto")
        strength.tap()
        XCTAssertTrue(app.buttons["Extra high"].waitForExistence(timeout: 3))
        picture("models 3 strength")
        app.buttons["Low"].firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Thinking strength' AND value == 'Low'")).firstMatch.waitForExistence(timeout: 3))
        // The strength stays, whichever model is chosen
        app.buttons["Gemini"].firstMatch.tap()
        XCTAssertTrue(strength.waitForNonExistence(timeout: 3), "It is there without the chosen model")
        model("Pro").tap()
        XCTAssertTrue(strength.waitForExistence(timeout: 3))
        XCTAssertEqual(strength.value as? String, "Low")
        tap("Show all")
        tap("Cohere")
        for _ in 0..<3 where !(model("Command A").exists && model("Command A").isHittable) { app.swipeUp(velocity: .slow) }
        model("Command A").tap()
        XCTAssertTrue(app.buttons["Favourite"].waitForExistence(timeout: 3))
        XCTAssertFalse(strength.exists, "A model that cannot think has a strength")
        XCTAssertFalse(app.staticTexts["Thinking"].exists)
        picture("models 4 cannot think")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Chat Model: Command A"].waitForExistence(timeout: 5))
    }

    /// Grey in the sheet, and an alert in place of a message that nobody would answer
    @MainActor func testAnOfflineModel() {
        open("--light", "--offline")
        app.buttons["Grok"].firstMatch.tap()
        XCTAssertTrue(model("4").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == '4' AND value == 'Offline'")).firstMatch.waitForExistence(timeout: 5), "The model that is offline does not say so")
        picture("models 5 offline")
        XCTAssertFalse(model("4").isEnabled, "A model that is offline can be chosen")
        app.buttons["Close"].firstMatch.tap()
        let box = app.textViews["message"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        box.tap()
        box.typeText("Are you there")
        tap("Send")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Nothing says that the model is offline")
        picture("models 6 offline alert")
        XCTAssertTrue(alert.label.hasSuffix("Is Offline"), alert.label)
        alert.buttons["Choose Model"].tap()
        XCTAssertTrue(app.buttons["OpenAI"].firstMatch.waitForExistence(timeout: 5), "The models did not open")
        app.buttons["OpenAI"].firstMatch.tap()
        model("GPT 5").tap()
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Chat Model: GPT 5"].waitForExistence(timeout: 5))
        XCTAssertEqual(box.value as? String, "Are you there", "The message is gone from the text field")
        tap("Send")
        waitForReply()
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    /// The star under a model adds it, and the one at the top shows them all, to be put in order
    @MainActor func testFavouriteModels() {
        open("--dark", "--grey")
        let star = app.buttons["Favourite"].firstMatch, list = app.buttons["Favourites"].firstMatch
        if !star.isSelected { star.tap() }
        app.buttons["OpenAI"].firstMatch.tap()
        model("GPT 5").tap()
        XCTAssertTrue(star.waitForExistence(timeout: 3))
        if !star.isSelected { star.tap() }
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Favourite' AND selected == YES")).firstMatch.waitForExistence(timeout: 3))
        list.tap()
        let first = model("Claude Sonnet"), second = model("OpenAI GPT 5")
        XCTAssertTrue(first.waitForExistence(timeout: 3) && second.exists, "The favourites have no whole names")
        XCTAssertFalse(app.buttons["Gemini"].exists, "The companies are still there")
        XCTAssertTrue(second.isSelected && list.isSelected)
        picture("models 7 favourites")
        XCTAssertLessThan(first.frame.minY, second.frame.minY)
        // iOS needs a moment before a lifted row follows the finger
        second.press(forDuration: 1, thenDragTo: first, withVelocity: 40, thenHoldForDuration: 2)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(second.frame.minY, first.frame.minY, "The order did not change")
        star.tap()
        XCTAssertTrue(second.waitForNonExistence(timeout: 3), "It is still a favourite")
        list.tap()
        XCTAssertTrue(app.buttons["Gemini"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["OpenAI"].firstMatch.isSelected, "It went to another company")
    }

    @MainActor func testSearchingModels() {
        open("--dark")
        picture("models 8 black")
        let search = app.textFields["Search"].firstMatch
        search.tap()
        search.typeText("mini openai")
        XCTAssertTrue(model("OpenAI GPT 5 Mini").waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Results"].exists && !app.buttons["Gemini"].exists && !model("OpenAI GPT 5").exists)
        picture("models 9 results")
        model("OpenAI GPT 5 Mini").tap()
        XCTAssertTrue(app.buttons["Favourite"].waitForExistence(timeout: 3))
        search.tap()
        search.typeText("xyz")
        XCTAssertTrue(app.staticTexts["No results"].waitForExistence(timeout: 3))
        app.buttons["Clear"].firstMatch.tap()
        XCTAssertTrue(app.buttons["OpenAI"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["OpenAI"].firstMatch.isSelected && model("GPT 5 Mini").isSelected, "It does not show where the chosen model is")
    }

    /// All companies in a card that scrolls by itself, and hands the finger on to the sheet at its ends
    @MainActor func testAllCompanies() {
        open("--dark", "--grey", "--many-models")
        XCTAssertFalse(app.buttons["Cohere"].exists, "A company beyond the first eight is there")
        let heading = app.staticTexts["Claude"].firstMatch, closed = heading.frame.minY, claude = app.buttons["Claude"].firstMatch, top = claude.frame.minY
        tap("Show all")
        XCTAssertTrue(app.buttons["Show fewer"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        picture("models 10 all")
        XCTAssertEqual(claude.frame.minY, top, accuracy: 1)
        let row = app.buttons["Qwen"].firstMatch.frame.minY - top, bar = app.buttons["Show fewer"].firstMatch
        let rows = (bar.frame.minY - top + 7) / row
        XCTAssertGreaterThan(rows, 3.4, "Hardly more companies than before")
        XCTAssertEqual(rows - rows.rounded(.down), 0.5, accuracy: 0.04, "The last row does not show its half")
        XCTAssertLessThan(bar.frame.maxY, app.windows.firstMatch.frame.height * 0.78, "The open card leaves no room for the models")
        XCTAssertGreaterThan(heading.frame.minY, closed + 100)

        // Slowly through the whole card and on
        func drag(_ from: Double, _ to: Double) {
            let window = app.windows.firstMatch.frame, start = app.coordinate(withNormalizedOffset: .zero)
            start.withOffset(CGVector(dx: window.midX, dy: from)).press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: window.midX, dy: to)), withVelocity: 300, thenHoldForDuration: 0.3)
        }
        func places(_ which: String) -> [Double] { (written("logos.txt") ?? "").split(separator: "\n").filter { $0.hasPrefix(which) }.compactMap { Double($0.dropFirst(which.count + 1)) } }
        func way(_ which: String) -> Double { (places(which).max() ?? 0) - (places(which).min() ?? 0) }
        let low = bar.frame.minY - 30, high = top + 20
        // The same finger moves the sheet as soon as the logos end, which do not spring back first. Where they end depends on the iPhone.
        var wentOn = false
        for _ in 0..<2 {
            forget("logos.txt")
            drag(low, high)
            Thread.sleep(forTimeInterval: 0.5)
            wentOn = wentOn || way("logos") > 20 && way("sheet") > 20
            XCTAssertEqual(places("logos").max() ?? 0, places("logos").last ?? 0, accuracy: 1, "The logos went beyond their end and back")
        }
        XCTAssertTrue(wentOn, "The finger was not handed on at the end of the logos")
        picture("models 11 scrolled")
        XCTAssertLessThan(claude.exists ? claude.frame.minY : -1000, top - 50, "The logos did not move")
        for _ in 0..<3 { drag(bar.exists ? min(bar.frame.minY - 30, low) : low, high) }
        picture("models 12 at the end")
        XCTAssertLessThan(bar.frame.minY, low - 60, "At the end of the logos the sheet does not move")
        XCTAssertTrue(title.exists)
        for _ in 0..<4 { drag(high + 60, low) }
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(title.exists, "The sheet closed with the finger on the logos")
        XCTAssertEqual(claude.frame.minY, top, accuracy: 3, "It is not back at the top")
        if let film = written("logos.txt") {
            let kept = XCTAttachment(string: film)
            kept.name = "logos.txt"
            kept.lifetime = .keepAlways
            add(kept)
            for which in ["logos", "sheet"] {
                let places = film.split(separator: "\n").filter { $0.hasPrefix(which) }.compactMap { Double($0.dropFirst(which.count + 1)) }
                for (old, new) in zip(places, places.dropFirst()) { XCTAssertLessThan(abs(new - old), 90, "The \(which) jumped from \(old) to \(new)") }
            }
        }

        // One from further down takes the eighth place while the card is closed
        tap("Kimi")
        XCTAssertTrue(app.buttons["Kimi"].firstMatch.isSelected)
        bar.tap()
        XCTAssertTrue(app.buttons["Show all"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        picture("models 13 eighth")
        XCTAssertTrue(app.buttons["Kimi"].firstMatch.exists && !app.buttons["Meta"].exists && !app.buttons["Cohere"].exists)
        XCTAssertEqual(app.buttons["Kimi"].firstMatch.frame.minY, app.buttons["Qwen"].firstMatch.frame.minY, accuracy: 1)
        XCTAssertEqual(claude.frame.minY, top, accuracy: 1)
    }

    /// A flick goes beyond the last logos and springs back, and the next finger still moves the sheet
    @MainActor func testTheLogosBounce() {
        open("--dark", "--grey", "--many-models")
        tap("Show all")
        Thread.sleep(forTimeInterval: 1)
        let bar = app.buttons["Show fewer"].firstMatch, before = bar.frame.minY
        func drag(_ speed: Double) {
            let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -0.6))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -200)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
        }
        var beyond = 0.0, places: [Double] = []
        for _ in 0..<4 where beyond < 3 {
            forget("logos.txt")
            drag(2500)
            Thread.sleep(forTimeInterval: 1.5)
            places = (written("logos.txt") ?? "").split(separator: "\n").filter { $0.hasPrefix("logos") }.compactMap { Double($0.dropFirst(6)) }
            print("BOUNCE \(places)")
            beyond = max(beyond, (places.max() ?? 0) - (places.last ?? 0))
        }
        XCTAssertGreaterThan(beyond, 2, "A flick ends without a bounce")
        XCTAssertEqual(bar.frame.minY, before, accuracy: 1, "The sheet moved before the logos were at their end")
        drag(400)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThan(bar.frame.minY, before - 60, "At the end of the logos the finger does not move the sheet")
        picture("models 15 after the bounce")
    }

    /// A fast finger that reaches the end of the logos on its way takes the sheet with it, which then goes on by itself and comes to rest
    @MainActor func testTheSheetGoesOnFromTheLogos() {
        open("--dark", "--grey", "--many-models")
        tap("Show all")
        Thread.sleep(forTimeInterval: 1)
        let x = app.windows.firstMatch.frame.midX, low = app.buttons["Show fewer"].firstMatch.frame.minY - 30, high = app.buttons["Claude"].firstMatch.frame.minY + 20
        func drag(_ speed: Double, hold: Double) {
            let zero = app.coordinate(withNormalizedOffset: .zero)
            zero.withOffset(CGVector(dx: x, dy: low)).press(forDuration: 0.05, thenDragTo: zero.withOffset(CGVector(dx: x, dy: high)), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: hold)
            Thread.sleep(forTimeInterval: 2)
        }
        func places(_ which: String) -> [Double] { (written("logos.txt") ?? "").split(separator: "\n").filter { $0.hasPrefix(which) }.compactMap { Double($0.dropFirst(which.count + 1)) } }
        drag(300, hold: 0.3)
        for name in ["logos.txt", "rates.txt"] { forget(name) }
        drag(1200, hold: 0)
        let logos = places("logos"), sheet = places("sheet")
        print("HAND logos \(logos), sheet \(sheet)")
        guard let first = logos.first, let end = logos.last, let from = sheet.first, let last = sheet.last else { return XCTFail("The finger was not handed on") }
        XCTAssertEqual(logos.max() ?? 0, end, accuracy: 1, "The logos went beyond their end")
        XCTAssertGreaterThan(last - from, low - high - (end - first) + 25, "The sheet stops with the finger")
        for (old, new) in zip(sheet, sheet.dropFirst()) { XCTAssertLessThan(abs(new - old), 90, "The sheet jumped from \(old) to \(new)") }
        let rates = (written("rates.txt") ?? "").split(separator: "\n").filter { $0.contains("sheet") }
        XCTAssertTrue(rates.first?.hasSuffix(" 120") == true && rates.last?.hasSuffix(" 0") == true, "It does not go on smoothly, or the screen cannot rest: \(rates)")
    }

    /// Models whose names say no company, prices of every kind, and the closing with a swipe
    @MainActor func testPricesAndOthers() {
        open("--light", "--many-models")
        tap("Show all")
        for _ in 0..<5 where !(app.buttons["Other"].exists && app.buttons["Other"].isHittable) {
            app.buttons["Show fewer"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -1)).press(forDuration: 0.05, thenDragTo: app.buttons["Show fewer"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: -6)))
        }
        app.buttons["Other"].firstMatch.tap()
        XCTAssertTrue(app.buttons["home-model"].waitForExistence(timeout: 3), "The model without a company is missing")
        app.buttons["Show fewer"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Other"].firstMatch.isSelected)
        tap("Claude")
        for (name, price) in [("Nine", "Price 1 of 5"), ("Ten", "Price 5 of 5"), ("Eleven", "Free")] {
            XCTAssertEqual(model(name).value as? String, price)
        }
        XCTAssertEqual(model("Twelve").value as? String ?? "", "", "A price that varies is shown")
        picture("models 14 prices")
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)), withVelocity: 1500, thenHoldForDuration: 0)
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "A swipe does not close it")
    }

    /// Nothing is cut off with the largest text
    @MainActor func testLargeText() {
        open("--light", "--many-models", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        picture("models 15 large text")
        let width = app.windows.firstMatch.frame.width
        for name in ["Claude", "OpenAI", "Close", "Favourites"] {
            let frame = app.buttons[name].firstMatch.frame
            XCTAssertTrue(frame.minX >= 0 && frame.maxX <= width, "\(name) does not fit")
        }
        XCTAssertGreaterThan(app.buttons["OpenAI"].firstMatch.frame.width, width / 4, "There are still four in a row")
        for _ in 0..<4 where !(app.buttons["Thinking strength"].exists && app.buttons["Thinking strength"].isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["Thinking strength"].isHittable)
        picture("models 16 large text below")
    }
}
