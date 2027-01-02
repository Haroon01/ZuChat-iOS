import XCTest

/// Only on the branch of the trials: the same steps with each kind of field
final class TrialTests: Walk {
    @MainActor private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    @MainActor private func swipe(_ from: Double, _ to: Double, _ speed: Double = 1200) {
        at(0.5, from).press(forDuration: 0.03, thenDragTo: at(0.5, to), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: 0)
        Thread.sleep(forTimeInterval: 1.2)
    }

    @MainActor private func run(_ kind: String, _ arguments: String...) {
        forget("trial.txt")
        start(["--light", "--trial", kind] + arguments)
        openDrawer()
        for name in ["Settings", "Assistants", "Cook", "Instructions"] { tap(name) }
        Thread.sleep(forTimeInterval: 1)
        picture("\(kind) 1")
        at(0.5, 0.222).tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 20)
        Thread.sleep(forTimeInterval: 1.5)
        picture("\(kind) 2 open")
        for letter in ["a", "b", "c", " ", "d", "e", "\n", "f"] {
            app.typeText(letter)
            Thread.sleep(forTimeInterval: 0.5)
        }
        picture("\(kind) 3 typed")
        for _ in 0..<3 { swipe(0.5, 0.2) }
        picture("\(kind) 4 swiped")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists { swipe(keyboard.frame.minY / 874 - 0.07, 0.98, 500) }
        picture("\(kind) 5 keyboard away")
        for _ in 0..<2 { swipe(0.7, 0.2) }
        picture("\(kind) 6 read on")
        at(0.5, 0.35).tap()
        Thread.sleep(forTimeInterval: 2)
        picture("\(kind) 7 tapped")
        app.typeText("g")
        Thread.sleep(forTimeInterval: 1)
        picture("\(kind) 8 typed")
        let notes = XCTAttachment(string: written("trial.txt") ?? "nothing")
        notes.name = "\(kind) notes"
        notes.lifetime = .keepAlways
        add(notes)
    }

    @MainActor func testForm() { run("form", "--long-prompt") }
    @MainActor func testShort() { run("short") }
    @MainActor func testNever() { run("never", "--long-prompt") }
    @MainActor func testImmediately() { run("immediately", "--long-prompt") }
    @MainActor func testScroll() { run("scroll", "--long-prompt") }
    @MainActor func testInline() { run("inline", "--long-prompt") }
    @MainActor func testNoTick() { run("notick", "--long-prompt") }
    @MainActor func testNoLimit() { run("nolimit", "--long-prompt") }
    @MainActor func testEditor() { run("editor", "--long-prompt") }
    @MainActor func testView() { run("view", "--long-prompt") }
    @MainActor func testOldView() { run("oldview", "--long-prompt") }
}
