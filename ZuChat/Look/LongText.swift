import SwiftUI

/// The text field of iOS for text that can get long. It has so many lines at most until it is tapped, and then as many as the text has, until the tick at the top.
/// Swiping the keyboard down only makes room for reading.
/// What is typed is kept here and handed on in a pause and at the end: everything that reads the settings of the app is drawn anew then.
struct LongText: View {
    let title: String
    let prompt: String
    let lines: ClosedRange<Int>
    @Binding var text: String
    /// Comes to the end of the text
    @Binding var added: String
    @Environment(\.writing) private var writing
    @Environment(\.savesAtOnce) private var savesAtOnce
    @State private var draft: String
    /// What was handed on last. Anything else in `text` was changed elsewhere, such as by Reset.
    @State private var saved: String
    @State private var isOpen = false
    @FocusState private var isFocused: Bool

    init(_ title: String, prompt: String = "", lines: ClosedRange<Int>, text: Binding<String>, added: Binding<String> = .constant("")) {
        self.title = title
        self.prompt = prompt
        self.lines = lines
        _text = text
        _added = added
        _draft = State(initialValue: text.wrappedValue)
        _saved = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        field
            .focused($isFocused)
            .accessibilityLabel(title)
            .onChange(of: draft) {
                #if DEBUG
                LetterTimes.begin()
                #endif
                if savesAtOnce { save() }
            }
            .task(id: draft) {
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { save() }
            }
            .onChange(of: text) {
                guard text != saved else { return }
                saved = text
                draft = text
            }
            .onChange(of: added) {
                guard !added.isEmpty else { return }
                draft += added
                added = ""
                save()
            }
            .onChange(of: isFocused) {
                guard isFocused else { return save() }
                open()
            }
            .onChange(of: writing?.isOpen) { if writing?.isOpen == false { withAnimation { isOpen = false } } }
            .onDisappear(perform: save)
            // iOS may end the app in the background
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in save() }
    }

    @ViewBuilder private var field: some View {
        switch Trial.kind {
        case "nolimit": TextField(prompt, text: $draft, axis: .vertical).lineLimit(isOpen ? nil : 8)
        case "editor": TextEditor(text: $draft).scrollDisabled(true).frame(height: isOpen ? nil : 174).fixedSize(horizontal: false, vertical: true)
        case "view", "oldview": TrialView(text: $draft, isOld: Trial.kind == "oldview") { open() }.frame(height: isOpen ? nil : 174, alignment: .top).clipped()
        default: TextField(prompt, text: $draft, axis: .vertical).lineLimit(isOpen ? lines.lowerBound...100_000 : lines)
        }
    }

    private func open() {
        withAnimation { isOpen = true }
        if Trial.kind != "notick" { writing?.isOpen = true }
    }

    private func save() {
        guard draft != saved else { return }
        saved = draft
        text = draft
    }
}

/// Whether a long text of the page is open
@Observable final class Writing { var isOpen = false }

extension EnvironmentValues {
    @Entry var writing: Writing?
    /// For text that only its page has, where a button saves it
    @Entry var savesAtOnce = false
}

extension View {
    /// A tick at the top while a long text is open, as in Notes. It closes the text and the keyboard.
    func endsWriting() -> some View { modifier(EndsWriting()) }
}

private struct EndsWriting: ViewModifier {
    @State private var writing = Writing()

    func body(content: Content) -> some View {
        content
            .environment(\.writing, writing)
            .toolbar {
                if writing.isOpen {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done Editing", systemImage: "checkmark") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            writing.isOpen = false
                        }
                    }
                }
            }
    }
}

#if DEBUG
/// How long the main thread works for each letter until it is on screen, for the tests
@MainActor private enum LetterTimes {
    private static var times: [Double] = []

    static func begin() {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        let start = CACurrentMediaTime()
        // After the screen was drawn, which is the last thing that is done
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max) { _, _ in
            MainActor.assumeIsolated {
                times.append((CACurrentMediaTime() - start) * 1000)
                try? times.map { String(format: "%.1f", $0) }.joined(separator: "\n").write(toFile: folder + "/letters.txt", atomically: true, encoding: .utf8)
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}
#endif
