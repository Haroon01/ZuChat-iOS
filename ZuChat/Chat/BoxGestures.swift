import SwiftUI

/// The swipes that belong to the message box:
/// - down on the box pulls the keyboard away, box and all, or makes a stretched box small again
/// - up on the box, or on a chat that is at its end, lifts the box until the keyboard comes up under it
struct BoxGestures: UIViewRepresentable {
    let motion: BoxMotion
    let isActive: () -> Bool
    /// Puts the cursor in the box
    let onOpen: () -> Void

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {
        view.motion = motion
        (view.puller.motion, view.puller.isActive) = (motion, isActive)
        (view.mover.motion, view.mover.isActive, view.mover.onOpen) = (motion, isActive, onOpen)
    }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.release() }

    /// Lies behind the message box and has its size
    final class Anchor: UIView {
        let puller = Puller()
        let mover = Mover()
        var motion: BoxMotion?
        /// Reaches from the top of the window to the keyboard, also while that follows a finger
        private let sensor = Sensor()
        /// Until then the keyboard moves by itself
        private var movesUntil = Date.distantPast

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            puller.box = self
            mover.box = self
            addSubview(puller)
            sensor.onChange = { [weak self] in self?.followed() }
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoves), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        }

        @objc private func keyboardMoves(_ note: Notification) {
            guard let window, let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let height = height(over: window.convert(end, from: window.screen.coordinateSpace).minY, in: window)
            // Keyboards for other text are not for the box
            guard height == 0 || window.firstText?.isDescendant(of: page ?? window) == true && puller.isActive() else { return }
            movesUntil = .now + (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25)
            motion?.keyboardMoves(to: height)
        }

        private func followed() {
            guard let window, let motion, motion.keyboard > 0, Date.now > movesUntil, UIView.inheritedAnimationDuration == 0, puller.isActive() else { return }
            motion.keyboardFollows(height(over: sensor.frame.maxY, in: window))
        }

        private func height(over top: Double, in window: UIWindow) -> Double { max(0, window.bounds.maxY - top - window.safeAreaInsets.bottom) }

        private var page: UIView? { chat }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            puller.frame = bounds
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // On the window, so that it sees touches on the text and the buttons too
            if let window {
                window.addSubview(sensor)
                window.keyboardLayoutGuide.usesBottomSafeArea = false
                sensor.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    sensor.topAnchor.constraint(equalTo: window.topAnchor), sensor.leadingAnchor.constraint(equalTo: window.leadingAnchor),
                    sensor.widthAnchor.constraint(equalToConstant: 1), sensor.bottomAnchor.constraint(equalTo: window.keyboardLayoutGuide.topAnchor),
                ])
                window.addGestureRecognizer(puller.panGestureRecognizer)
                window.addGestureRecognizer(mover.pan)
            }
        }

        func release() {
            sensor.removeFromSuperview()
            for pan in [puller.panGestureRecognizer, mover.pan] { pan.view?.removeGestureRecognizer(pan) }
        }
    }

    private final class Sensor: UIView {
        var onChange: () -> Void = {}

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            onChange()
        }
    }

    /// Lifts and shrinks the box
    final class Mover: NSObject, UIGestureRecognizerDelegate {
        weak var box: UIView?
        var motion: BoxMotion?
        var isActive: () -> Bool = { false }
        var onOpen: () -> Void = {}
        private var shrinks = false
        /// The touch began where a swipe up may open the keyboard
        private var canLift = false
        #if DEBUG
        private var samples: [String] = []
        #endif

        lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            return pan
        }()

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            canLift = false
            guard isActive(), let window = pan.view as? UIWindow, let box, box.window != nil, window.rootViewController?.presentedViewController == nil else { return false }
            if box.convert(box.bounds, to: window).contains(touch.location(in: window)) {
                canLift = true
                return true
            }
            // On the chat: only when it was at rest at its end, or fits on the screen
            guard let chat = box.chat, let touched = touch.view, touched.isDescendant(of: chat) else { return false }
            var view: UIView? = touched, scrolls = 0
            while let current = view, current !== chat {
                if let scroll = current as? UIScrollView {
                    let end = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
                    guard !scroll.isDecelerating, scroll.contentOffset.y >= end - 2 else { return false }
                    scrolls += 1
                }
                view = current.superview
            }
            // The bar at the top is no part of the scroll view
            canLift = scrolls > 0
            return canLift
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard isActive(), let motion, let window = pan.view, let box else { return false }
            let speed = pan.velocity(in: window)
            guard abs(speed.y) > abs(speed.x) else { return false }
            if motion.isExpanded {
                let start = pan.location(in: window)
                guard speed.y > 0, box.convert(box.bounds, to: window).contains(start) else { return false }
                shrinks = true
                // Text that is scrolled down goes back to its start first
                guard let text = box.window?.firstText, text.convert(text.bounds, to: window).contains(start) else { return true }
                return text.contentOffset.y <= 1
            }
            shrinks = false
            return canLift && speed.y < 0 && window.firstText == nil
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }

        @objc private func moved(_ pan: UIPanGestureRecognizer) {
            guard let motion else { return }
            let way = pan.translation(in: pan.view).y, speed = pan.velocity(in: pan.view).y
            switch pan.state {
            case .began:
                pan.setTranslation(.zero, in: pan.view)
                #if DEBUG
                samples = []
                #endif
            case .changed:
                if shrinks { motion.shrink(by: way) } else if motion.lift(by: -way) { onOpen() }
            case .ended, .cancelled, .failed:
                if shrinks { motion.endShrink(speed: speed) } else if motion.endLift(speed: pan.state == .ended ? -speed : 0) { onOpen() }
            default: break
            }
            #if DEBUG
            guard let box, let window = box.window, let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
            // What was drawn for the finger's place before this one
            let top = box.layer.presentation().map { Double($0.convert($0.bounds, to: window.layer.presentation()).minY) } ?? 0
            samples.append("\(shrinks ? "shrink" : "lift") \(Int(pan.location(in: window).y)) \(Int(top))")
            if pan.state == .ended { try? samples.joined(separator: "\n").write(toFile: folder + "/box.txt", atomically: true, encoding: .utf8) }
            #endif
        }
    }

    /// iOS moves the keyboard with the finger only for a scroll view, so this one exists for its gesture alone
    final class Puller: UIScrollView, UIGestureRecognizerDelegate {
        weak var box: UIView?
        var motion: BoxMotion?
        var isActive: () -> Bool = { false }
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
            guard isActive(), recognizer === panGestureRecognizer, let window, let box else { return false }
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
            guard speed.y > abs(speed.x), motion?.isExpanded != true, let text = window.firstText else { return false }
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
    /// The view of the chat page
    var chat: UIView? {
        var next: UIResponder? = self
        while let current = next {
            if let bars = current as? UINavigationController { return bars.view }
            next = current.next
        }
        return nil
    }

    /// The message box's text, if it is being typed in
    var firstText: UITextView? {
        if let text = self as? UITextView, text.isFirstResponder { return text }
        for view in subviews { if let text = view.firstText { return text } }
        return nil
    }
}
