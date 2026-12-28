import XCTest

final class SettingsTests: Walk {
    @MainActor func testProviders() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Providers")
        picture("provider 1 list")
        tap("OpenRouter")
        picture("provider 2 configuration")
        tap("Models")
        picture("provider 3 models")
        tap("Available Models")
        picture("provider 4 available")
        tap("Close")
        tap("Add New Model")
        picture("provider 5 new model")
    }

    @MainActor func testAssistants() {
        start("--light")
        openDrawer()
        tap("Settings")
        tap("Assistants")
        picture("assistant 1 list")
        tap("Default Assistant")
        picture("assistant 2 page")
        for name in ["Basic Settings", "Prompts", "Local Tools"] {
            tap(name)
            picture("assistant 3 \(name)")
            XCTAssertFalse(app.searchFields.allElementsBoundByIndex.contains { $0.isHittable }, "A search field stayed behind")
            app.swipeUp()
            picture("assistant 3 \(name) end")
            back()
        }
        tap("Memory")
        picture("assistant 4 memory")
        tap("Cooking")
        picture("assistant 5 memory file")
        tap("Edit")
        picture("assistant 6 memory editor")
    }
}
