import SwiftUI

/// The swipes that belong to the message box:
/// - down on the box pulls the keyboard away, box and all, or makes a stretched box small again
/// - up on the box lifts it until the keyboard comes up under it. The chat itself only scrolls and bounces.
struct BoxGestures: UIViewRepresentable {
    let motion: BoxMotion
    let isActive: () -> Bool
    /// Puts the cursor in the box, or takes it out
    let onOpen: (Bool) -> Void

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {
        view.motion = motion
        motion.space = { [weak view] in view?.space ?? 0 }
        (view.puller.motion, view.puller.isActive) = (motion, isActive)
        (view.mover.motion, view.mover.isActive, view.mover.onOpen) = (motion, isActive, onOpen)
    }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.release() }

    /// Lies behind the message box and has its size
    final class Anchor: UIView {
        let puller = Puller()
        let mover = Mover()
        var motion: BoxMotion?
        private let finger = Finger()

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            puller.box = self
            mover.box = self
            addSubview(puller)
            finger.box = self
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoves), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
            for name in [UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidHideNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(keyboardArrived), name: name, object: nil)
            }
        }

        /// Makes sure that the box is where the keyboard is, should iOS have changed its mind on the way without saying so
        @objc private func keyboardArrived(_ note: Notification) {
            guard let window, let motion, !finger.isDown, let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let height = height(over: window.convert(end, from: window.screen.coordinateSpace).minY, in: window)
            #if DEBUG
            Diary.note("\(note.name == UIResponder.keyboardDidShowNotification ? "did show" : "did hide") \(Int(height)), box at \(Int(motion.keyboard)), text \(window.firstText != nil)")
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                Diary.note("later the box is at \(Int(self.convert(self.bounds, to: window).minY)) for \(Int(motion.keyboard))")
            }
            #endif
            guard height != motion.keyboard, height == 0 || window.firstText?.isDescendant(of: page ?? window) == true && puller.isActive() else { return }
            motion.keyboardMoves(to: height)
        }

        @objc private func keyboardMoves(_ note: Notification) {
            guard let window, let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let height = height(over: window.convert(end, from: window.screen.coordinateSpace).minY, in: window)
            #if DEBUG
            Diary.note("will be \(Int(height)), text \(window.firstText != nil), active \(puller.isActive())")
            #endif
            // Keyboards for other text are not for the box
            guard height == 0 || window.firstText?.isDescendant(of: page ?? window) == true && puller.isActive() else { return }
            finger.hasNews = true
            motion?.keyboardMoves(to: height)
        }

        private func height(over top: Double, in window: UIWindow) -> Double { max(0, window.bounds.maxY - top - window.safeAreaInsets.bottom) }

        private var page: UIView? { chat?.view }

        /// From below the bar at the top to where the box ends, with some air under the bar
        var space: Double {
            guard let window else { return 0 }
            let bar = chat.map { $0.navigationBar.convert($0.navigationBar.bounds, to: window).maxY } ?? window.safeAreaInsets.top
            return window.bounds.height - window.safeAreaInsets.bottom - 2 - bar - 8
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            puller.frame = bounds
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // On the window, so that it sees touches on the text and the buttons too
            if let window {
                window.addGestureRecognizer(finger.pan)
                window.addGestureRecognizer(puller.panGestureRecognizer)
                window.addGestureRecognizer(mover.pan)
            }
        }

        func release() {
            for pan in [puller.panGestureRecognizer, mover.pan, finger.pan] { pan.view?.removeGestureRecognizer(pan) }
        }
    }

    /// Moves the box with the keyboard while that is pulled down. iOS tells nobody where the keyboard is then, but it keeps to a rule:
    /// its top edge stays as far below the finger as its padding says, and never goes above its place.
    final class Finger: NSObject, UIGestureRecognizerDelegate {
        weak var box: Anchor?
        /// iOS has said where the keyboard goes next
        var hasNews = false
        var isDown: Bool { pan.state == .began || pan.state == .changed }
        private weak var list: UIScrollView?
        private var padding = 0.0
        private var top = 0.0
        private var rest = 0.0

        lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.startsAfter(2)
            // Only watches
            pan.cancelsTouchesInView = false
            pan.delaysTouchesEnded = false
            return pan
        }()

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let box, let motion = box.motion, motion.keyboard > 0, box.puller.isActive(), let window = box.window, let top = box.puller.keyboardTop else { return false }
            let place = touch.location(in: window), frame = box.convert(box.bounds, to: window)
            (self.top, rest) = (top, motion.keyboard)
            // The same as the puller tells iOS
            padding = Puller.padding(from: place.y, to: top, isOnBox: frame.contains(place))
            list = nil
            var view = touch.view
            while let current = view, list == nil {
                list = current as? UIScrollView
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc private func moved(_ pan: UIPanGestureRecognizer) {
            guard let box, let motion = box.motion else { return }
            switch pan.state {
            case .began:
                hasNews = false
                motion.isTouched(true)
            case .changed:
                guard !hasNews, box.puller.isDraggedNow || list?.isDragging == true else { return }
                motion.keyboardFollows(max(0, rest - max(0, pan.location(in: pan.view).y + padding - top)))
            case .ended, .cancelled, .failed:
                // iOS now closes the keyboard or puts it back, and says so unless it hardly moved
                let rest = self.rest
                motion.isTouched(false)
                Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    if !hasNews, motion.keyboard > 0, motion.keyboard != rest { motion.keyboardMoves(to: rest) }
                }
            default: break
            }
        }
    }

    /// Lifts the box onto the keyboard, and from there makes it taller and small again
    final class Mover: NSObject, UIGestureRecognizerDelegate {
        weak var box: UIView?
        var motion: BoxMotion?
        var isActive: () -> Bool = { false }
        var onOpen: (Bool) -> Void = { _ in }
        private var shrinks = false
        #if DEBUG
        private var samples: [String] = []
        #endif

        lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.startsAfter(Puller.slack)
            return pan
        }()

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isActive(), let window = pan.view as? UIWindow, let box, box.window != nil, window.rootViewController?.presentedViewController == nil else { return false }
            began = touch.timestamp
            button.found(touch)
            return box.convert(box.bounds, to: window).contains(touch.location(in: window))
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
            // A box on its way up can be caught and brought back
            guard let text = window.firstText else { return speed.y < 0 || motion.isLifted }
            // On the keyboard it gets taller. Downwards is up to the puller.
            guard speed.y < 0, motion.keyboard > 0 else { return false }
            // Long text scrolls to its end first, where it is anyway while typing, but for the room below the last line. Beside the text there is nothing to scroll.
            return !text.convert(text.bounds, to: window).contains(pan.location(in: window)) || text.contentOffset.y + text.bounds.height >= text.contentSize.height - text.textContainerInset.bottom - 12
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }

        /// When the finger came down
        private var began = 0.0
        private var isQuick: Bool { ProcessInfo.processInfo.systemUptime - began < 0.3 }

        /// Near the cursor the magnifier of iOS takes a finger at once. A swipe still moves the box; only a finger that rests moves the cursor.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard isQuick else { return false }
            if button.isHeld(by: other) { return true }
            guard !(other is UIPanGestureRecognizer && other.view is UIScrollView), let text = (pan.view as? UIWindow)?.firstText else { return false }
            return other.view?.isDescendant(of: text) == true
        }

        private let button = ButtonUnderFinger()

        private func takeFromCursor() {
            guard let text = (pan.view as? UIWindow)?.firstText else { return }
            func free(_ view: UIView) {
                for other in view.gestureRecognizers ?? [] where other.state == .began || other.state == .changed {
                    other.isEnabled = false
                    other.isEnabled = true
                }
                view.subviews.forEach(free)
            }
            free(text)
        }

        @objc private func moved(_ pan: UIPanGestureRecognizer) {
            guard let motion else { return }
            let way = pan.translation(in: pan.view).y, speed = pan.velocity(in: pan.view).y
            switch pan.state {
            case .began:
                pan.setTranslation(.zero, in: pan.view)
                takeFromCursor()
                button.letGo()
                motion.isTouched(true)
                if !shrinks { motion.beginLift() }
                #if DEBUG
                samples = []
                #endif
            case .changed:
                if shrinks { motion.shrink(by: way) } else if motion.lift(by: -way) { onOpen(true) }
            case .ended, .cancelled, .failed:
                motion.isTouched(false)
                if shrinks { motion.endShrink(speed: speed) } else if let opens = motion.endLift(speed: pan.state == .ended ? -speed : 0) { onOpen(opens) }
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
        private(set) var keyboardTop: Double?
        var isDraggedNow: Bool { panGestureRecognizer.state == .began || panGestureRecognizer.state == .changed }

        /// The keyboard starts to move when the finger is this far above it: at once, wherever the finger is.
        /// A chat starts to scroll only after 10 points, and the keyboard with it. The box is quicker.
        static func padding(from finger: Double, to top: Double, isOnBox: Bool) -> Double { max(0, top - finger - (isOnBox ? slack : 10)) }
        /// The box starts to move after this much, without a jump
        static let slack = 4.0

        init() {
            super.init(frame: .zero)
            keyboardDismissMode = .interactive
            alwaysBounceVertical = true
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            scrollsToTop = false
            panGestureRecognizer.maximumNumberOfTouches = 1
            panGestureRecognizer.startsAfter(Self.slack)
            panGestureRecognizer.addTarget(self, action: #selector(started))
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
            began = touch.timestamp
            button.found(touch)
            let padding = Self.padding(from: place.y, to: keyboardTop ?? frame.maxY, isOnBox: isInside)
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

        private var began = 0.0
        private let button = ButtonUnderFinger()

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            recognizer === panGestureRecognizer && ProcessInfo.processInfo.systemUptime - began < 0.3 && button.isHeld(by: other)
        }

        @objc private func started() { if panGestureRecognizer.state == .began { button.letGo() } }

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

/// A button with a menu takes the finger as soon as it comes down, and no swipe could begin there. A quick swipe takes it from the button;
/// a finger that rests opens the menu.
@MainActor private final class ButtonUnderFinger {
    private weak var view: UIView?
    private var holding: [UIGestureRecognizer] = []

    func found(_ touch: UITouch) {
        holding = []
        view = touch.view
        while let current = view, !(current is UIControl) { view = current.superview }
        #if DEBUG
        Diary.note("touch on \(touch.view.map { String(describing: type(of: $0)) } ?? "nothing"), button \(view.map { String(describing: type(of: $0)) } ?? "none")")
        #endif
    }

    func isHeld(by other: UIGestureRecognizer) -> Bool {
        #if DEBUG
        Diary.note("beside \(type(of: other)) \(other.state.rawValue) of \(other.view.map { String(describing: type(of: $0)) } ?? "nothing")")
        #endif
        guard let view, !(other is UIPanGestureRecognizer), other.view?.isDescendant(of: view) == true else { return false }
        if !holding.contains(other) { holding.append(other) }
        return true
    }

    /// As if the finger had never been on it
    func letGo() {
        for other in holding where other.state == .began || other.state == .changed {
            other.isEnabled = false
            other.isEnabled = true
        }
        holding = []
    }
}

private extension UIView {
    /// Holds the chat page and its bar
    var chat: UINavigationController? {
        var next: UIResponder? = self
        while let current = next {
            if let bars = current as? UINavigationController { return bars }
            next = current.next
        }
        return nil
    }

    /// The message box's text, if it is being typed in
    var firstText: UITextView? {
        if let text = self as? UITextView, !(text is SelectView), text.isFirstResponder { return text }
        for view in subviews { if let text = view.firstText { return text } }
        return nil
    }
}
