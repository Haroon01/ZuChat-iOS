import SwiftUI

/// A field for very long text in a row of a list. While nobody types in it, it shows the first lines, and as soon as someone does, all of it.
/// Typing stays here: the text is handed on in a pause and at the end, as what reads it can take a while with each letter.
struct LongText: View {
    let title: String
    let prompt: String
    @Binding var text: String
    /// Puts something in where the cursor is
    let cursor: Cursor
    @State private var isOpen = false
    /// Of all the text
    @State private var full = 0.0
    /// Read, so that the height follows the size of text in iOS
    @Environment(\.dynamicTypeSize) private var size

    private static let lines = 8.0

    @MainActor final class Cursor {
        fileprivate weak var writer: TextWriter?
        func insert(_ text: String) { writer?.insert(text) }
    }

    var body: some View {
        let _ = size
        let font = UIFont.preferredFont(forTextStyle: .body), closed = (font.lineHeight * Self.lines).rounded(.up)
        LongTextView(title: title, prompt: prompt, text: $text, isOpen: isOpen, font: font, closed: closed, cursor: cursor) { open in
            withAnimation(.smooth(duration: 0.3)) { isOpen = open }
        } onHeight: { full = $0 }
            .frame(height: isOpen ? max(closed, full) : closed)
    }
}

/// Ends the typing, so that all text is where it belongs
@MainActor enum Keyboard {
    static func close() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

extension View {
    /// A tick at the top while the keyboard is there, as in Notes. It can be swiped down as well.
    func closesKeyboard() -> some View { modifier(ClosesKeyboard()) }
}

private struct ClosesKeyboard: ViewModifier {
    @State private var isTyping = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                if isTyping { ToolbarItem(placement: .topBarTrailing) { Button("Done", systemImage: "checkmark") { Keyboard.close() } } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in withAnimation { isTyping = true } }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in withAnimation { isTyping = false } }
    }
}

private struct LongTextView: UIViewRepresentable {
    @Environment(\.theme) private var theme
    @Environment(\.autocorrectionDisabled) private var isPrivate
    let title: String
    let prompt: String
    @Binding var text: String
    let isOpen: Bool
    let font: UIFont
    let closed: Double
    let cursor: LongText.Cursor
    let onOpen: (Bool) -> Void
    let onHeight: (Double) -> Void

    func makeCoordinator() -> TextWriter { TextWriter() }

    func makeUIView(context: Context) -> TextWindow {
        let window = TextWindow(), writer = context.coordinator
        window.text.delegate = writer
        window.text.accessibilityLabel = title
        window.text.accessibilityHint = prompt
        window.text.text = text
        window.prompt.text = prompt
        writer.watch(window)
        return window
    }

    func updateUIView(_ window: TextWindow, context: Context) {
        let writer = context.coordinator
        writer.read = { text }
        writer.write = { text = $0 }
        writer.onOpen = onOpen
        cursor.writer = writer
        window.onHeight = onHeight
        window.font = font
        window.closed = closed
        window.isOpen = isOpen
        window.text.tintColor = UIColor(theme.accent)
        let correction = isPrivate ? UITextAutocorrectionType.no : .default
        if window.text.autocorrectionType != correction {
            window.text.autocorrectionType = correction
            window.text.spellCheckingType = isPrivate ? .no : .default
            window.text.inlinePredictionType = isPrivate ? .no : .default
            window.text.reloadInputViews()
        }
        writer.update()
    }

    static func dismantleUIView(_ window: TextWindow, coordinator: TextWriter) { coordinator.save() }
}

/// What is typed, and when it is handed on
@MainActor private final class TextWriter: NSObject, UITextViewDelegate {
    weak var window: TextWindow?
    var read: () -> String = { "" }
    var write: (String) -> Void = { _ in }
    var onOpen: (Bool) -> Void = { _ in }
    /// Typed, but not handed on yet
    private var isNew = false
    private var pause: Task<Void, Never>?

    func watch(_ window: TextWindow) {
        self.window = window
        // iOS may end the app in the background
        NotificationCenter.default.addObserver(self, selector: #selector(save), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardCame), name: UIResponder.keyboardDidShowNotification, object: nil)
    }

    /// Takes over what was changed elsewhere, such as by a backup
    func update() {
        guard !isNew, let window else { return }
        let text = read()
        guard window.text.text != text else { return }
        window.text.text = text
        window.measure()
    }

    @objc func save() {
        pause?.cancel()
        guard isNew, let window else { return }
        isNew = false
        write(window.text.text)
    }

    @objc private func keyboardCame() { window?.showCursor() }

    func insert(_ new: String) {
        guard let window else { return }
        if window.text.isFirstResponder { return window.text.insertText(new) }
        window.text.text += new
        isNew = true
        window.measure()
        save()
        // It would not be seen otherwise
        if window.isCut { window.text.becomeFirstResponder() }
    }

    func textViewDidBeginEditing(_ view: UITextView) { onOpen(true) }

    func textViewDidEndEditing(_ view: UITextView) {
        save()
        onOpen(false)
        window?.showBeginning()
    }

    func textViewDidChange(_ view: UITextView) {
        isNew = true
        window?.measure()
        window?.showCursor()
        pause?.cancel()
        pause = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.save() }
        }
    }

    func textViewDidChangeSelection(_ view: UITextView) { window?.showCursor() }

    #if DEBUG
    func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        LetterTimes.begin()
        return true
    }
    #endif
}

/// The text has its full height all the time, and this shows as much of it as there is room for. So nothing in it moves when it opens.
private final class TextWindow: UIView {
    let text = WholeText(usingTextLayoutManager: false)
    let prompt = UILabel()
    private let fade = CAGradientLayer()
    var onHeight: (Double) -> Void = { _ in }
    var font = UIFont.preferredFont(forTextStyle: .body) { didSet { if font != oldValue { adopt() } } }
    var closed = 0.0
    var isOpen = false { didSet { if isOpen != oldValue { setNeedsLayout() } } }
    private var full = 0.0
    private var waits = false

    /// Not all of it can be seen while it is closed
    var isCut: Bool { full > closed + 1 }

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        text.backgroundColor = .clear
        text.textColor = .label
        text.isScrollEnabled = false
        text.textContainerInset = .zero
        text.textContainer.lineFragmentPadding = 0
        // Only the paragraph that is typed in is laid out again
        text.layoutManager.allowsNonContiguousLayout = false
        prompt.textColor = .placeholderText
        prompt.numberOfLines = 0
        prompt.isAccessibilityElement = false
        fade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        addSubview(prompt)
        addSubview(text)
        adopt()
    }

    required init?(coder: NSCoder) { nil }

    private func adopt() {
        text.font = font
        prompt.font = font
        measure()
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // It knows where the keyboard is only after it was asked for once
        _ = window?.keyboardLayoutGuide
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if text.frame.width != bounds.width { measure() } else { place() }
        prompt.frame = CGRect(x: 0, y: 0, width: bounds.width, height: prompt.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        fade.locations = [0, NSNumber(value: max(0, 1 - 32 / max(Double(bounds.height), 1))), 1]
        layer.mask = !isOpen && isCut ? fade : nil
        CATransaction.commit()
        if isOpen { showCursor() }
    }

    /// How high the text is. What did not change keeps its layout, so this takes no longer with a long text.
    func measure() {
        prompt.isHidden = text.hasText
        guard bounds.width > 0 else { return }
        if text.frame.width != bounds.width { text.frame.size.width = bounds.width }
        let container = text.textContainer
        container.heightTracksTextView = false
        if container.size.height < 1_000_000 { container.size = CGSize(width: bounds.width, height: 10_000_000) }
        text.layoutManager.ensureLayout(for: container)
        let used = text.layoutManager.usedRect(for: container).maxY, lastLine = text.layoutManager.extraLineFragmentRect.maxY
        let height = Double(max(used, lastLine).rounded(.up))
        let isNew = height != full
        full = height
        place()
        guard isNew else { return }
        setNeedsLayout()
        // Not in the middle of a layout of SwiftUI
        Task { onHeight(full) }
    }

    private func place() {
        let frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(CGFloat(full), bounds.height))
        if text.frame != frame { text.frame = frame }
    }

    private var list: UIScrollView? {
        var next = superview
        while let view = next {
            if let list = view as? UIScrollView { return list }
            next = view.superview
        }
        return nil
    }

    /// Scrolls the list as far as the cursor needs it, once the row has its new height
    func showCursor() {
        guard !waits, text.isFirstResponder else { return }
        waits = true
        DispatchQueue.main.async { [self] in
            waits = false
            guard let window, let list, !list.isTracking, !list.isDecelerating, text.isFirstResponder, text.selectedRange.length == 0, let place = text.selectedTextRange?.end else { return }
            let caret = list.convert(text.caretRect(for: place), from: text).insetBy(dx: 0, dy: -12)
            guard caret.minY.isFinite, caret.maxY.isFinite else { return }
            let keyboard = window.keyboardLayoutGuide.layoutFrame, end = list.bounds.maxY - list.adjustedContentInset.bottom
            let top = list.contentOffset.y + list.adjustedContentInset.top, bottom = keyboard.isEmpty ? end : min(end, list.convert(keyboard, from: window).minY)
            guard bottom - top > caret.height else { return }
            let way = caret.maxY > bottom ? caret.maxY - bottom : caret.minY < top ? caret.minY - top : 0
            if abs(way) > 0.5 { list.contentOffset.y += way }
        }
    }

    /// Back to its first lines when it closes while they are far above
    func showBeginning() {
        guard let list else { return }
        let top = list.convert(CGPoint.zero, from: self).y - 16 - list.adjustedContentInset.top
        guard top < list.contentOffset.y else { return }
        // A finger that closed the keyboard would go on moving the list
        list.panGestureRecognizer.isEnabled = false
        list.panGestureRecognizer.isEnabled = true
        UIView.animate(withDuration: 0.3) { list.contentOffset.y = max(top, -list.adjustedContentInset.top) }
    }
}

/// Only what can be seen of it is there for VoiceOver
private final class WholeText: LocalText {
    override var accessibilityFrame: CGRect {
        get { superview.map { UIAccessibility.convertToScreenCoordinates($0.bounds, in: $0) } ?? super.accessibilityFrame }
        set { super.accessibilityFrame = newValue }
    }
}

/// iOS would send what is copied to the other devices of the user as well, which private text must not
class LocalText: UITextView {
    private var chosen: String? { selectedTextRange.flatMap { text(in: $0) }.flatMap { $0.isEmpty ? nil : $0 } }

    override func copy(_ sender: Any?) {
        guard Clipboard.staysHere(), let chosen else { return super.copy(sender) }
        Clipboard.copy(chosen)
    }

    override func cut(_ sender: Any?) {
        guard Clipboard.staysHere(), let chosen else { return super.cut(sender) }
        Clipboard.copy(chosen)
        deleteBackward()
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
