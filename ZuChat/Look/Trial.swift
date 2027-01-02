import SwiftUI

/// Only on the branch of the trials: which kind of field is tried, and what the app notes about it
@MainActor enum Trial {
    static let kind: String = {
        let all = ProcessInfo.processInfo.arguments
        guard let i = all.firstIndex(of: "--trial"), all.indices.contains(i + 1) else { return "" }
        return all[i + 1]
    }()

    private static let began = CACurrentMediaTime()
    private static var lines: [String] = []
    private static var isOn = false
    private static var woke = 0.0
    private static var busy: Double?
    private static var state = ""
    private static var lastStack = 0.0
    private static var timer: Timer?

    static func log(_ text: String) {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        lines.append(String(format: "%.2f ", CACurrentMediaTime() - began) + text)
        try? lines.joined(separator: "\n").write(toFile: folder + "/trial.txt", atomically: true, encoding: .utf8)
    }

    static func begin() {
        guard !kind.isEmpty, !isOn else { return }
        isOn = true
        for (old, new) in [(#selector(UIScrollView.setContentOffset(_:animated:)), #selector(UIScrollView.trialSet(_:animated:))),
                           (#selector(UIScrollView.scrollRectToVisible(_:animated:)), #selector(UIScrollView.trialShow(_:animated:))),
                           (#selector(setter: UIScrollView.contentOffset), #selector(UIScrollView.trialPut(_:)))] {
            if let a = class_getInstanceMethod(UIScrollView.self, old), let b = class_getInstanceMethod(UIScrollView.self, new) { method_exchangeImplementations(a, b) }
        }
        NotificationCenter.default.addObserver(forName: UITextView.textDidChangeNotification, object: nil, queue: nil) { _ in MainActor.assumeIsolated { typed() } }
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification, UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification, UIResponder.keyboardWillChangeFrameNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in MainActor.assumeIsolated { log(name.rawValue) } }
        }
        let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.max) { _, activity in
            MainActor.assumeIsolated {
                if activity == .afterWaiting { woke = CACurrentMediaTime() } else if let sum = busy { busy = sum + CACurrentMediaTime() - woke }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        let timer = Timer(timeInterval: 0.2, repeats: true) { _ in MainActor.assumeIsolated { look() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        log("begin \(kind)")
    }

    /// All the work of the main thread within 0.35 s of a letter
    static func typed() {
        guard isOn, busy == nil else { return }
        busy = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if let sum = busy { log(String(format: "LETTER %.1f ms", sum * 1000)) }
            busy = nil
        }
    }

    static func find<T: UIView>(_ type: T.Type, in view: UIView, where fits: (T) -> Bool) -> T? {
        if let view = view as? T, fits(view) { return view }
        for next in view.subviews.reversed() { if let found = find(type, in: next, where: fits) { return found } }
        return nil
    }

    /// Where the page stands
    private static func look() {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
              let text = find(UITextView.self, in: window, where: { $0.text.count > 30 }) else { return }
        var parent = text.superview, names: [String] = []
        while let view = parent, !(view is UIScrollView) { names.append("\(type(of: view))"); parent = view.superview }
        guard let scroll = parent as? UIScrollView else { return }
        let frame = text.convert(text.bounds, to: window)
        let new = "offset \(Int(scroll.contentOffset.y)) of \(Int(scroll.contentSize.height)) inset \(Int(scroll.adjustedContentInset.top)) \(Int(scroll.adjustedContentInset.bottom)) text \(Int(frame.minY))...\(Int(frame.maxY)) first \(text.isFirstResponder) inner \(text.isScrollEnabled) \(Int(text.contentOffset.y))"
        if state.isEmpty { log("text is \(type(of: text)) TextKit 2 \(text.textLayoutManager != nil) letters \(text.text.count), page is \(type(of: scroll)) \(type(of: scroll).superclass() ?? NSObject.self)") }
        if new != state { log(new) }
        state = new
    }

    static func moved(_ view: UIScrollView, _ how: String, _ y: Double) {
        guard isOn, view.bounds.height > 300 else { return }
        if how == "put" {
            guard !view.isTracking, !view.isDecelerating, abs(view.contentOffset.y - y) > 3, CACurrentMediaTime() - lastStack > 0.4 else { return }
        }
        lastStack = CACurrentMediaTime()
        log("MOVED \(how) \(type(of: view)) from \(Int(view.contentOffset.y)) to \(Int(y)) tracking \(view.isTracking) decelerating \(view.isDecelerating)")
        for line in Thread.callStackSymbols.dropFirst(2).prefix(26) {
            let parts: [String] = line.split(separator: " ").map(String.init).filter { !$0.hasPrefix("0x") }
            let short: String = parts.dropFirst().joined(separator: " ")
            lines.append("      \(short.prefix(190))")
        }
    }
}

extension UIScrollView {
    @objc fileprivate func trialSet(_ point: CGPoint, animated: Bool) {
        Trial.moved(self, "set animated \(animated)", point.y)
        trialSet(point, animated: animated)
    }

    @objc fileprivate func trialShow(_ rect: CGRect, animated: Bool) {
        Trial.moved(self, "show \(Int(rect.height)) high animated \(animated)", rect.minY)
        trialShow(rect, animated: animated)
    }

    @objc fileprivate func trialPut(_ point: CGPoint) {
        Trial.moved(self, "put", point.y)
        trialPut(point)
    }
}

/// UITextView as it is, as high as its text
struct TrialView: UIViewRepresentable {
    @Binding var text: String
    var isOld = false
    let onFocus: () -> Void

    final class Writer: NSObject, UITextViewDelegate {
        var write: (String) -> Void = { _ in }
        var onFocus: () -> Void = {}
        func textViewDidBeginEditing(_ textView: UITextView) { onFocus() }
        func textViewDidChange(_ textView: UITextView) { write(textView.text); textView.invalidateIntrinsicContentSize() }
    }

    func makeCoordinator() -> Writer { Writer() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: !isOld)
        view.delegate = context.coordinator
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.accessibilityLabel = "Instructions"
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.write = { text = $0 }
        context.coordinator.onFocus = onFocus
        if view.text != text { view.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 330
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}
