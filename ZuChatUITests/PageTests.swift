import XCTest

final class PageTests: Walk {
    @MainActor private func pages(_ mode: String) {
        start(mode)
        openDrawer()
        app.textFields["search"].tap()
        app.typeText("dripping")
        picture("\(mode) page search")
        tap("Clear")
        app.swipeUp()
        picture("\(mode) page search cleared")
        tap("Statistics")
        picture("\(mode) page statistics")
        app.swipeUp()
        picture("\(mode) page statistics end")
        back()
        tap("Settings")
        picture("\(mode) page settings")
        for name in ["OpenRouter", "Models", "Appearance", "Chats", "Backup", "Storage", "About"] {
            tap(name)
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5), "\(name) did not open")
            picture("\(mode) page \(name)")
            if ["Appearance", "Chats"].contains(name) {
                app.swipeUp()
                picture("\(mode) page \(name) end")
            }
            // The pages behind these
            for (page, deeper) in [("Models", "Prompt for Titles"), ("Models", "Prompt for Memory"), ("Appearance", "Code Blocks"), ("Storage", "Files")] where page == name {
                tap(deeper)
                XCTAssertTrue(app.navigationBars[deeper].waitForExistence(timeout: 5), "\(deeper) did not open")
                picture("\(mode) page \(deeper)")
                back()
            }
            back()
        }
    }

    /// The same as on the release, such as "v0.1.1"
    @MainActor func testTheVersionInAbout() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("About")
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 5), "About did not open")
        let version = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "(Version, )?v[0-9]+([.][0-9]+)+")).firstMatch
        XCTAssertTrue(version.exists, "The version has no v")
        print("PLACE version: \(version.exists ? version.label : "none")")
        picture("page version")
    }

    @MainActor func testPagesInLight() { pages("--light") }
    @MainActor func testPagesInDark() { pages("--dark") }
}
