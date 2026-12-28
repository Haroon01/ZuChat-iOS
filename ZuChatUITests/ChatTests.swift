import XCTest

final class ChatTests: Walk {
    @MainActor private func chats(_ mode: String) {
        start(mode)
        picture("\(mode) 01 new chat")
        openDrawer()
        picture("\(mode) 02 drawer")
        tap("Everything Markdown can do")
        // The diagram needs a moment
        Thread.sleep(forTimeInterval: 4)
        picture("\(mode) 03 markdown end")
        app.swipeDown()
        picture("\(mode) 04 markdown middle")
        app.swipeDown()
        app.swipeDown()
        picture("\(mode) 05 markdown start")
        for (index, title) in ["Rainfall chart", "Choosing a laptop", "Photo of a flag"].enumerated() {
            openDrawer()
            tap(title)
            if title == "Rainfall chart" { Thread.sleep(forTimeInterval: 1) }
            picture("\(mode) 0\(index + 6) \(title)")
        }
    }

    @MainActor func testChatsInLight() { chats("--light") }
    @MainActor func testChatsInDark() { chats("--dark") }
}
