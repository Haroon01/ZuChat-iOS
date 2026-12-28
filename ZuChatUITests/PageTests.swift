import XCTest

final class PageTests: Walk {
    @MainActor private func pages(_ mode: String) {
        start(mode)
        openDrawer()
        tap("Chat History")
        picture("\(mode) page history")
        back()
        tap("Search Chats")
        app.typeText("dripping")
        picture("\(mode) page search")
        tap("Close")
        back()
        tap("Statistics")
        picture("\(mode) page statistics")
        app.swipeUp()
        picture("\(mode) page statistics end")
        back()
        tap("Settings")
        picture("\(mode) page settings")
        tap("Preferences")
        picture("\(mode) page preferences")
        for name in ["Theme", "Notifications", "General", "UI Preferences"] {
            tap(name)
            picture("\(mode) page \(name)")
            app.swipeUp()
            picture("\(mode) page \(name) end")
            back()
        }
        back()
        for name in ["Default Model and Prompt", "Data Backup", "Storage Management", "About"] {
            tap(name)
            picture("\(mode) page \(name)")
            back()
        }
    }

    @MainActor func testPagesInLight() { pages("--light") }
    @MainActor func testPagesInDark() { pages("--dark") }
}
