import SwiftUI

/// Lets a finger that starts anywhere on the message box pull the keyboard down, box and all. A swipe up opens it.
struct KeyboardPull: UIViewRepresentable {
    let onLift: () -> Void

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) { view.puller.onLift = onLift }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.release() }

    /// Lies behind the message box and has its size
    final class Anchor: UIView {
        let puller = Puller()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            puller.box = self
            addSubview(puller)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            puller.frame = bounds
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // On the window, so that it sees touches on the text and the buttons too
            if let window { window.addGestureRecognizer(puller.panGestureRecognizer) }
        }

        func release() { puller.panGestureRecognizer.view?.removeGestureRecognizer(puller.panGestureRecognizer) }
    }

    /// iOS moves the keyboard with the finger only for a scroll view, so this one exists for its gesture alone
    final class Puller: UIScrollView, UIGestureRecognizerDelegate {
        weak var box: UIView?
        var onLift: () -> Void = {}
        /// The top edge of the open keyboard in the window
        private var keyboardTop: Double?

        init() {
            super.init(frame: .zero)
            keyboardDismissMode = .interactive
            alwaysBounceVertical = true
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            scrollsToTop = false
            panGestureRecognizer.maximumNumberOfTouches = 1
            for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidChangeFrameNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved), name: name, object: nil)
            }
            #if DEBUG
            panGestureRecognizer.addTarget(self, action: #selector(trace))
            #endif
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        @objc private func keyboardMoved(_ note: Notification) {
            guard let window, let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboardTop = window.convert(frame, from: window.screen.coordinateSpace).minY
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard recognizer === panGestureRecognizer, let window, let box else { return false }
            let place = touch.location(in: window), frame = box.convert(box.bounds, to: window)
            let isInside = frame.contains(place)
            // The keyboard starts to move when the finger is this far above it: at once on the box, and at the box's top edge elsewhere
            let top = keyboardTop ?? frame.maxY
            let padding = max(0, top - (isInside ? place.y : frame.minY))
            var view: UIView? = self
            while let current = view {
                current.keyboardLayoutGuide.keyboardDismissPadding = padding
                view = current.superview
            }
            return isInside
        }

        override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard recognizer === panGestureRecognizer, let window else { return super.gestureRecognizerShouldBegin(recognizer) }
            let speed = panGestureRecognizer.velocity(in: window)
            guard abs(speed.y) > abs(speed.x) else { return false }
            guard let text = window.firstText else {
                if speed.y < 0 { onLift() }
                return false
            }
            guard speed.y > 0 else { return false }
            // Long text scrolls back to its start first
            return text.contentOffset.y <= 1
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            // The list behind the box and the text in it wait until it is clear that this is no pull
            recognizer === panGestureRecognizer && other is UIPanGestureRecognizer && other.view is UIScrollView
        }

        #if DEBUG
        private var link: CADisplayLink?
        private var samples: [String] = []

        /// Writes down where the finger, the box and the keyboard are, for the tests
        @objc private func trace() {
            guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
            switch panGestureRecognizer.state {
            case .began:
                samples = []
                link = CADisplayLink(target: self, selector: #selector(sample))
                link?.add(to: .main, forMode: .common)
            case .ended, .cancelled, .failed:
                link?.invalidate()
                link = nil
                try? samples.joined(separator: "\n").write(toFile: folder + "/pull.txt", atomically: true, encoding: .utf8)
            default: break
            }
        }

        @objc private func sample() {
            guard let window, let box, let shown = box.layer.presentation(), let root = window.layer.presentation() else { return }
            let finger = panGestureRecognizer.location(in: window).y, top = shown.convert(shown.bounds, to: root).minY
            samples.append("\(Int(finger)) \(Int(top)) \(Int(keyboardTop ?? 0))")
        }
        #endif
    }
}

private extension UIView {
    /// The message box's text, if it is being typed in
    var firstText: UITextView? {
        if let text = self as? UITextView, text.isFirstResponder { return text }
        for view in subviews { if let text = view.firstText { return text } }
        return nil
    }
}
