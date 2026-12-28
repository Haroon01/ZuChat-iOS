import SwiftUI

/// Ties the chat to the message box: takes the height of the box at every frame, also in the middle of an animation
struct Rider: View, Animatable {
    var lift: Double
    var keyboard: Double
    let motion: BoxMotion
    let isActive: Bool
    let jumps: Int
    let isPinned: Bool
    let isEmpty: Bool
    let tail: Place

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(lift, keyboard) }
        set { (lift, keyboard) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Follower(isActive: isActive, jumps: jumps, box: Follower.Box(
            raised: BoxMotion.gap(max(0, lift, keyboard)), goal: BoxMotion.gap(max(0, motion.lift, motion.keyboard)),
            reserved: BoxMotion.gap(max(0, motion.reserved)), isPinned: isPinned, isEmpty: isEmpty, tail: tail
        ), onFar: { [motion] in if motion.showsEnd != $0 { motion.showsEnd = $0 } })
    }
}

/// Reads the box here, so that the list is not done again while it moves
struct RidesBox: View {
    let motion: BoxMotion
    let isActive: Bool
    let jumps: Int
    let isPinned: Bool
    let isEmpty: Bool
    let tail: Place

    var body: some View { Rider(lift: motion.lift, keyboard: motion.keyboard, motion: motion, isActive: isActive, jumps: jumps, isPinned: isPinned, isEmpty: isEmpty, tail: tail) }
}

/// Glides the scroll view it lies in to its end for as long as it is active, so that growing text moves up smoothly instead of line by line.
/// In the chat it also moves it with the message box.
struct Follower: UIViewRepresentable {
    let isActive: Bool
    /// Goes up when the end was asked for, which stops a scroll view that is still rolling
    var jumps = 0
    var box: Box?
    /// The end of the chat went out of sight, or came back
    var onFar: (Bool) -> Void = { _ in }

    struct Box {
        /// How far the message box is above its place now, where it is going, and what the page keeps free for that
        let raised, goal, reserved: Double
        /// A sent message stays at the top while its reply is written
        let isPinned: Bool
        let isEmpty: Bool
        /// Lies where the last message ends: there can be free space below it
        let tail: Place
    }

    func makeUIView(context: Context) -> Glider {
        let view = Glider()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Glider, context: Context) {
        if view.jumps != jumps {
            view.jumps = jumps
            view.stopRolling()
        }
        view.isActive = isActive
        view.onFar = onFar
        if let box { view.follow(box) }
    }
    static func dismantleUIView(_ view: Glider, coordinator: ()) {
        view.isActive = false
        view.letGo()
    }

    final class Glider: UIView {
        private let clock = FrameClock()
        /// Kept here as a scroll view rounds its own to whole pixels
        private var y = 0.0
        #if DEBUG
        private var samples: [Int] = []
        #endif

        var jumps = 0

        func stopRolling() {
            guard let scroll, !scroll.isTracking else { return }
            scroll.setContentOffset(scroll.contentOffset, animated: false)
            y = scroll.contentOffset.y
        }

        var isActive = false {
            didSet {
                guard isActive != oldValue else { return }
                if isActive {
                    y = Double(scroll?.contentOffset.y ?? 0)
                    clock.start { [weak self] in self?.step($0) }
                } else {
                    clock.stop()
                    look()
                    #if DEBUG
                    if samples.count > 30, let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] {
                        try? samples.map(String.init).joined(separator: " ").write(toFile: folder + "/scroll.txt", atomically: true, encoding: .utf8)
                    }
                    samples = []
                    #endif
                }
            }
        }

        private var scroll: UIScrollView? {
            var view = superview
            while let current = view {
                if let scroll = current as? UIScrollView { return scroll }
                view = current.superview
            }
            return nil
        }

        // MARK: With the message box

        private var box: Box?
        /// The box is on its way, and the chat with it
        private var isRiding = false
        /// What covers the end of the chat while the box is in its place
        private var cover = 0.0
        /// How far the end of the last message is behind the top of the box, which stays so. Below 0 there is free space between them.
        private var distance = 0.0
        /// The box comes up under a chat with free space at its end: it uses that up first, and then takes the chat along
        private var pushes: Double?
        /// The way of the box over which that distance goes to nothing
        private var fold: (from: Double, to: Double)?
        /// How fast the finger that let go of the chat was
        private var speed = 0.0
        var onFar: (Bool) -> Void = { _ in }
        private var isFar = false
        private var sizes: NSKeyValueObservation?
        /// The finger moves the chat itself
        private var isFree = false
        private var wasDragged = false
        private var beganAtEnd = false
        private var turn = 0
        private var watch: NSKeyValueObservation?
        #if DEBUG
        private var links: [String] = []
        #endif

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach()
        }

        private func attach() {
            guard window != nil, watch == nil, box != nil, let scroll else { return }
            // Nothing else may move the chat while it is tied to the box, such as iOS making room for the keyboard
            watch = scroll.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated {
                self?.place()
                self?.look()
            } }
            sizes = scroll.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.look() } }
            scroll.panGestureRecognizer.addTarget(self, action: #selector(dragged))
        }

        func letGo() {
            watch = nil
            sizes = nil
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(dragged))
        }

        @objc private func dragged(_ pan: UIPanGestureRecognizer) {
            if pan.state == .ended { speed = pan.velocity(in: pan.view?.window).y }
            guard pan.state == .began, let scroll, let box else { return }
            if !isRiding { cover = scroll.adjustedContentInset.bottom - box.raised }
            beganAtEnd = end(of: scroll, box.raised) - scroll.contentOffset.y < 40
        }

        /// Where the scroll view is when the last message lies on the box
        private func end(of scroll: UIScrollView, _ raised: Double, cover own: Double? = nil) -> Double {
            var last = Double(scroll.contentSize.height)
            if let view = box?.tail.view, view.window != nil { last = min(last, Double(view.convert(view.bounds, to: scroll).maxY) + 24) }
            return last + (own ?? cover) + raised - scroll.bounds.height
        }

        /// Says whether the last message is out of sight. While the box or the chat is being moved there is no answer yet.
        private func look() {
            guard let box, let scroll, !isRiding, abs(box.raised - box.reserved) < 0.5 else { return }
            let far = !box.isEmpty && !isActive && end(of: scroll, box.raised, cover: scroll.adjustedContentInset.bottom - box.raised) - scroll.contentOffset.y > 120
            guard far != isFar else { return }
            isFar = far
            // Not in the middle of laying out
            Task { onFar(isFar) }
        }

        func follow(_ new: Box) {
            let old = box
            box = new
            defer {
                if isRiding, abs(new.raised - new.reserved) < 0.5 {
                    turn += 1
                    arrive(turn)
                } else if old?.isEmpty != new.isEmpty { look() }
            }
            attach()
            guard let old, let scroll, old.raised != new.raised else { return }
            if !isRiding {
                cover = scroll.adjustedContentInset.bottom - old.raised
                isRiding = true
                wasDragged = false
                fold = nil
                distance = end(of: scroll, old.raised) - scroll.contentOffset.y
                pushes = distance < -1 ? old.raised : nil
                isFree = false
            }
            // The keyboard goes after sending, and the sent message is on its way to the top
            if new.isPinned, new.goal < old.raised { isFree = true }
            if scroll.isTracking {
                wasDragged = true
            } else if wasDragged {
                // The finger let go of the chat and the keyboard, which now goes up or down
                wasDragged = false
                distance = end(of: scroll, old.raised) - scroll.contentOffset.y
                pushes = nil
                // A flick goes on by itself
                if speed > 300 { isFree = true } else if beganAtEnd, distance < 160 {
                    fold = (old.raised, new.goal)
                    scroll.setContentOffset(scroll.contentOffset, animated: false)
                } else { isFree = true }
            }
            place()
        }

        private var wanted: Double? {
            guard isRiding, !isFree, !wasDragged, let box, let scroll, !scroll.isTracking else { return nil }
            var rest = distance
            if let pushes { rest = min(0, distance + max(0, box.raised - pushes)) }
            if let fold, abs(fold.to - fold.from) > 1 { rest *= 1 - min(max((box.raised - fold.from) / (fold.to - fold.from), 0), 1) }
            return max(-Double(scroll.adjustedContentInset.top), end(of: scroll, box.raised) - rest)
        }

        private func place() {
            guard let scroll, let wanted, abs(scroll.contentOffset.y - wanted) > 0.2 else { return }
            scroll.contentOffset.y = wanted
            y = wanted
            #if DEBUG
            links.append("\(Int(box?.raised ?? 0)) \(Int(end(of: scroll, box?.raised ?? 0) - scroll.contentOffset.y))")
            #endif
        }

        /// The page needs a moment to make room for the keyboard, and the box may move on
        private func arrive(_ own: Int) {
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard own == turn, isRiding else { return }
                place()
                isRiding = false
                look()
                #if DEBUG
                if let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] {
                    try? links.joined(separator: "\n").write(toFile: folder + "/link.txt", atomically: true, encoding: .utf8)
                }
                links = []
                #endif
            }
        }

        // MARK: To the end

        private func step(_ seconds: Double) {
            guard !isRiding, let scroll, !scroll.isTracking, !scroll.isDecelerating else { return }
            let inset = scroll.adjustedContentInset
            if let box { cover = inset.bottom - box.raised }
            let last: Double = if let box { end(of: scroll, box.raised) } else { Double(scroll.contentSize.height + inset.bottom - scroll.bounds.height) }
            let goal = max(-Double(inset.top), last)
            if abs(scroll.contentOffset.y - y) > 1.5 { y = scroll.contentOffset.y }
            let gap = goal - y
            y = abs(gap) < 0.4 ? goal : y + gap * (1 - exp(-seconds * 9))
            if scroll.contentOffset.y != y { scroll.contentOffset.y = y }
            #if DEBUG
            samples.append(Int(y))
            #endif
        }
    }
}
