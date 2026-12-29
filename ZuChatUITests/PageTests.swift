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
        tap("Preferences")
        picture("\(mode) page preferences")
        for name in ["Notifications", "General", "UI Preferences"] {
            tap(name)
            picture("\(mode) page \(name)")
            app.swipeUp()
            picture("\(mode) page \(name) end")
            back()
        }
        back()
        for name in ["Default Models", "Data Backup", "Storage Management", "About, About this app"] {
            tap(name)
            picture("\(mode) page \(name)")
            back()
        }
    }

    @MainActor func testPagesInLight() { pages("--light") }
    @MainActor func testPagesInDark() { pages("--dark") }
}
