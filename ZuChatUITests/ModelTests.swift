import XCTest

/// The sheet that chooses a model
final class ModelTests: Walk {
    @MainActor private var pill: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Chat Model'")).firstMatch }
    @MainActor private var title: XCUIElement { app.staticTexts["Select Model"] }

    @MainActor private func open(_ arguments: String...) {
        start(arguments)
        pill.tap()
        XCTAssertTrue(app.buttons["Anthropic"].waitForExistence(timeout: 10), "There are no companies")
        Thread.sleep(forTimeInterval: 1)
    }

    /// A model is a button with its name; its price is the value
    @MainActor private func model(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }

    @MainActor func testCompaniesAndTheirModels() {
        open("--light")
        picture("models 1 light")
        XCTAssertTrue(app.staticTexts["Balance $12.42"].waitForExistence(timeout: 5), "The balance is missing")
        // Four in a row, in this order
        let names = ["Anthropic", "OpenAI", "Google", "DeepSeek", "Qwen", "Mistral", "xAI", "Meta"], frames = names.map { app.buttons[$0].firstMatch.frame }
        for (place, frame) in frames.enumerated() {
            XCTAssertEqual(frame.minY, frames[place / 4 * 4].minY, accuracy: 1, "\(names[place]) is in another row")
            if place % 4 > 0 { XCTAssertGreaterThan(frame.minX, frames[place - 1].maxX - 1, "\(names[place]) is in the wrong order") }
            XCTAssertGreaterThan(min(frame.width, frame.height), 44)
        }
        XCTAssertGreaterThan(frames[4].minY, frames[0].maxY)
        // It opens where the model in use is
        XCTAssertTrue(app.buttons["Anthropic"].firstMatch.isSelected)
        XCTAssertTrue(model("Claude Sonnet").isSelected && !model("Claude Haiku").isSelected)
        XCTAssertEqual(model("Claude Haiku").value as? String, "Price 3 of 5")
        XCTAssertEqual(model("Claude Haiku").frame.height, 52, accuracy: 1)

        app.buttons["Google"].firstMatch.tap()
        XCTAssertTrue(model("Gemini Pro").waitForExistence(timeout: 3))
        XCTAssertFalse(model("Claude Sonnet").exists, "The models of two companies are there")
        XCTAssertTrue(app.buttons["Google"].firstMatch.isSelected && !app.buttons["Anthropic"].firstMatch.isSelected)
        XCTAssertFalse(app.buttons["Favourite"].exists, "Something is open under a model that is not chosen")
        model("Gemini Pro").tap()
        XCTAssertTrue(app.buttons["Favourite"].waitForExistence(timeout: 3), "Nothing opened under the chosen model")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(title.exists && model("Gemini Pro").isSelected, "Choosing closed the sheet")
        for ability in ["Pictures", "Tools", "Thinking"] { XCTAssertTrue(app.staticTexts[ability].exists, "\(ability) is missing") }
        picture("models 2 another company")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Chat Model: Gemini (Pro)"].waitForExistence(timeout: 5), "The model was not chosen")
    }

    /// A company with many models: the main ones open, and the others in groups that open in place
    @MainActor func testGroups() {
        open("--dark", "--grey", "--groups")
        app.buttons["Google"].firstMatch.tap()
        let argon = model("Gemini 4 Argon"), old = model("Gemini 3.7 Flash"), previous = app.buttons["Previous Versions"].firstMatch, media = app.buttons["Image and Audio"].firstMatch, other = app.buttons["Other Models"].firstMatch
        XCTAssertTrue(argon.waitForExistence(timeout: 3))
        argon.tap()
        // It opens with Google at the next time, which has more than fits
        reopen(argon)
        picture("models 17 groups")
        somethingIsCutOff()
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        picture("models 18 groups below")
        // The dearest first, and the variant after its model
        let main = ["Gemini 4 Argon", "Gemini 3.1 Pro Preview", "Gemini 3.1 Pro Preview Custom Tools", "Gemini 4 Neon", "Gemini 3.8 Flash", "Gemini 3.5 Flash Lite"].map { model($0).frame.minY }
        XCTAssertEqual(main, main.sorted())
        let long = model("Gemini 3.1 Pro Preview Custom Tools"), window = app.windows.firstMatch.frame
        XCTAssertTrue(long.frame.height >= 52 && long.frame.maxX <= window.maxX, "A long name has no room")
        for (group, count) in [(previous, 3), (media, 2), (other, 3)] { XCTAssertEqual(group.value as? String, "\(count) models, closed") }
        XCTAssertTrue(previous.frame.maxY <= media.frame.minY + 1 && media.frame.maxY <= other.frame.minY + 1)
        XCTAssertFalse(old.exists)

        // Open in place: what was tapped stays where it is
        let place = previous.frame.minY
        previous.tap()
        XCTAssertTrue(old.waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(previous.value as? String, "3 models, open")
        XCTAssertEqual(previous.frame.minY, place, accuracy: 2, "The title moved away from the finger")
        XCTAssertTrue(old.frame.minY >= previous.frame.maxY - 1 && old.frame.maxY <= media.frame.minY + 1, "The models are not under their title")
        picture("models 18b open")
        // Chosen there, it shows everything there, and nothing comes in above it. What was under the model before is gone, so it may move up.
        let row = old.frame.minY
        old.tap()
        XCTAssertTrue(app.buttons["Favourite"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        picture("models 19 chosen in a group")
        XCTAssertTrue(old.isSelected && !app.staticTexts["In Use"].exists)
        XCTAssertTrue(old.frame.minY <= row + 2 && old.isHittable, "The chosen model moved away from the finger")
        // With its group closed it stands on top
        previous.tap()
        XCTAssertTrue(app.staticTexts["In Use"].waitForExistence(timeout: 3))

        reopen(old)
        picture("models 20 in use")
        somethingIsCutOff()
        let title = app.staticTexts["In Use"].firstMatch
        XCTAssertTrue(title.exists && old.isSelected)
        XCTAssertTrue(title.frame.maxY <= old.frame.minY && old.frame.maxY <= argon.frame.minY, "It is not on top")
        XCTAssertTrue(app.buttons["Favourite"].firstMatch.frame.maxY <= argon.frame.minY && app.buttons["Thinking strength"].firstMatch.frame.maxY <= argon.frame.minY)
        // Any other company has nothing of it
        app.buttons["OpenAI"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 3))
        XCTAssertFalse(previous.exists, "A company with two models has groups")
        app.buttons["Google"].firstMatch.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        argon.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 3), "A main model stands on top as well")
    }

    /// Search and favourites know every model, folded or not
    @MainActor func testFoldedModelsAreFound() {
        open("--light", "--groups")
        let search = app.textFields["Search"].firstMatch
        search.tap()
        search.typeText("gemma 31b")
        let gemma = model("Google Gemma 4 31B")
        XCTAssertTrue(gemma.waitForExistence(timeout: 3))
        gemma.tap()
        let star = app.buttons["Favourite"].firstMatch
        XCTAssertTrue(star.waitForExistence(timeout: 3))
        if !star.isSelected { star.tap() }
        app.buttons["Clear"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["In Use"].waitForExistence(timeout: 3), "It does not show what was found")
        XCTAssertTrue(app.buttons["Google"].firstMatch.isSelected && model("Gemma 4 31B").isSelected)
        picture("models 21 found in a group")
        app.buttons["Favourites"].firstMatch.tap()
        XCTAssertTrue(gemma.waitForExistence(timeout: 3) && gemma.isSelected)
        app.buttons["Favourites"].firstMatch.tap()
        // The names of models that are in a group, and the second name of one that is not shown
        search.tap()
        search.typeText("flash image")
        XCTAssertTrue(model("Google Nano Banana 2").waitForExistence(timeout: 3))
    }

    /// Nothing of the groups is cut off with the largest text
    @MainActor func testGroupsWithLargeText() {
        open("--light", "--groups", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        app.buttons["Google"].firstMatch.tap()
        let previous = app.buttons["Previous Versions"].firstMatch, width = app.windows.firstMatch.frame.width
        for _ in 0..<12 where !(previous.exists && previous.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(previous.isHittable)
        XCTAssertTrue(previous.frame.minX >= 0 && previous.frame.maxX <= width)
        picture("models 22 groups with large text")
        previous.tap()
        for _ in 0..<4 where !(model("Gemini 3.7 Flash").exists && model("Gemini 3.7 Flash").isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(model("Gemini 3.7 Flash").isHittable)
    }

    /// The sheet as it opens the next time
    @MainActor private func reopen(_ chosen: XCUIElement) {
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        pill.tap()
        XCTAssertTrue(chosen.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1)
    }

    /// A row goes on beyond the bottom edge, which says that there is more
    @MainActor private func somethingIsCutOff() {
        let edge = app.windows.firstMatch.frame.maxY
        let rows = app.buttons.allElementsBoundByIndex.filter { $0.label.hasPrefix("Gemini") || ["Previous Versions", "Image and Audio", "Other Models"].contains($0.label) }.map { ($0.label, $0.frame) }
        XCTAssertTrue(rows.contains { edge - $0.1.minY >= 18 && $0.1.maxY - edge >= 6 }, "Nothing says that there is more: the edge is at \(edge), the rows at \(rows)")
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
        app.buttons["Google"].firstMatch.tap()
        XCTAssertTrue(strength.waitForNonExistence(timeout: 3), "It is there without the chosen model")
        model("Gemini Pro").tap()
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
        app.buttons["xAI"].firstMatch.tap()
        XCTAssertTrue(model("Grok 4").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Grok 4' AND value == 'Offline'")).firstMatch.waitForExistence(timeout: 5), "The model that is offline does not say so")
        picture("models 5 offline")
        XCTAssertFalse(model("Grok 4").isEnabled, "A model that is offline can be chosen")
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
        XCTAssertFalse(app.buttons["Google"].exists, "The companies are still there")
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
        XCTAssertTrue(app.buttons["Google"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["OpenAI"].firstMatch.isSelected, "It went to another company")
    }

    @MainActor func testSearchingModels() {
        open("--dark")
        picture("models 8 black")
        let search = app.textFields["Search"].firstMatch
        search.tap()
        search.typeText("mini openai")
        XCTAssertTrue(model("OpenAI GPT 5 Mini").waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Results"].exists && !app.buttons["Google"].exists && !model("OpenAI GPT 5").exists)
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
        let heading = app.staticTexts["Anthropic"].firstMatch, closed = heading.frame.minY, claude = app.buttons["Anthropic"].firstMatch, top = claude.frame.minY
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
        let moonshot = app.buttons["Moonshot AI"].firstMatch
        for _ in 0..<8 where !(moonshot.exists && moonshot.isHittable && moonshot.frame.maxY < bar.frame.minY) { drag(low, low - 90) }
        moonshot.tap()
        XCTAssertTrue(app.buttons["Moonshot AI"].firstMatch.isSelected)
        bar.tap()
        XCTAssertTrue(app.buttons["Show all"].waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 1)
        picture("models 13 eighth")
        XCTAssertTrue(app.buttons["Moonshot AI"].firstMatch.exists && !app.buttons["Meta"].exists && !app.buttons["Cohere"].exists)
        XCTAssertEqual(app.buttons["Moonshot AI"].firstMatch.frame.minY, app.buttons["Qwen"].firstMatch.frame.minY, accuracy: 1)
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
        let x = app.windows.firstMatch.frame.midX, low = app.buttons["Show fewer"].firstMatch.frame.minY - 30, high = app.buttons["Anthropic"].firstMatch.frame.minY + 20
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
        tap("Anthropic")
        for (name, price) in [("Claude Nine", "Price 1 of 5"), ("Claude Ten", "Price 5 of 5"), ("Claude Eleven", "Free")] {
            XCTAssertEqual(model(name).value as? String, price)
        }
        XCTAssertEqual(model("Claude Twelve").value as? String ?? "", "", "A price that varies is shown")
        picture("models 14 prices")
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)), withVelocity: 1500, thenHoldForDuration: 0)
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "A swipe does not close it")
    }

    /// Nothing is cut off with the largest text
    @MainActor func testLargeText() {
        open("--light", "--many-models", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        picture("models 15 large text")
        let width = app.windows.firstMatch.frame.width
        for name in ["Anthropic", "OpenAI", "Close", "Favourites"] {
            let frame = app.buttons[name].firstMatch.frame
            XCTAssertTrue(frame.minX >= 0 && frame.maxX <= width, "\(name) does not fit")
        }
        XCTAssertGreaterThan(app.buttons["OpenAI"].firstMatch.frame.width, width / 4, "There are still four in a row")
        for _ in 0..<4 where !(app.buttons["Thinking strength"].exists && app.buttons["Thinking strength"].isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["Thinking strength"].isHittable)
        picture("models 16 large text below")
    }
}
