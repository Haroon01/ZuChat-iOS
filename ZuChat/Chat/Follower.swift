import SwiftUI

/// Ties the chat to the message box: takes the height of the box at every frame, also in the middle of an animation
struct Rider: View, Animatable {
    var lift: Double
    var keyboard: Double
    let reserved: Double
    let motion: BoxMotion
    let isActive: Bool
    let jumps: Int
    let turn: String?
    let isEmpty: Bool
    let tail: Place
    let question: Place
    let onDrag: () -> Void

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(lift, keyboard) }
        set { (lift, keyboard) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Follower(isActive: isActive, jumps: jumps, box: Follower.Box(
            raised: BoxMotion.gap(max(0, lift, keyboard)), goal: BoxMotion.gap(max(0, motion.lift, motion.keyboard)),
            reserved: BoxMotion.gap(max(0, reserved)), full: BoxMotion.gap(motion.full), turn: turn, isEmpty: isEmpty, tail: tail, question: question
        ), motion: motion, onDrag: onDrag, onFar: { [motion] in if motion.showsEnd != $0 { motion.showsEnd = $0 } })
    }
}

/// Reads the box here, so that the list is not done again while it moves
struct RidesBox: View {
    let motion: BoxMotion
    let isActive: Bool
    let jumps: Int
    let turn: String?
    let isEmpty: Bool
    let tail: Place
    let question: Place
    let onDrag: () -> Void

    var body: some View {
        let _ = motion.changes
        Rider(lift: motion.lift, keyboard: motion.keyboard, reserved: motion.reserved, motion: motion, isActive: isActive, jumps: jumps, turn: turn, isEmpty: isEmpty, tail: tail, question: question, onDrag: onDrag)
    }
}

/// Glides the scroll view it lies in to its end for as long as it is active, so that growing text moves up smoothly instead of line by line.
/// In the chat it also moves it with the message box.
struct Follower: UIViewRepresentable {
    let isActive: Bool
    /// Goes up when the end was asked for, which stops a scroll view that is still rolling
    var jumps = 0
    var box: Box?
    var motion: BoxMotion?
    /// A finger moves the chat
    var onDrag: () -> Void = {}
    /// The end of the chat went out of sight, or came back
    var onFar: (Bool) -> Void = { _ in }

    struct Box {
        /// How far the message box is above its place now, where it is going, what the page keeps free for that, and how far it goes at most
        let raised, goal, reserved, full: Double
        /// The sent message that stays at the top while its reply is written
        let turn: String?
        let isEmpty: Bool
        /// Lies where the last message ends: there can be free space below it
        let tail: Place
        /// Lies on the part of that sent message that stays in view
        let question: Place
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
        view.onDrag = onDrag
        if let box { view.follow(box) }
        motion?.onRise = { [weak view] in view?.begin(BoxMotion.gap($0)) }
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
                    isSent = false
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
        /// Where the chat is while the box is in its place, and how much of the box's way it goes along. Kept until the chat itself is
        /// scrolled, so that it comes back to the same point however often the box goes up and down.
        private var way: (start: Double, share: Double)?
        /// The chat was at its end when the box left
        private var isAtEnd = false
        /// A message was sent, and is on its way to the top
        private var isSent = false
        /// For how long the list has not had the new message yet
        private var waited = 0.0
        /// How fast the finger that let go of the chat was
        private var speed = 0.0
        var onFar: (Bool) -> Void = { _ in }
        var onDrag: () -> Void = {}
        private var isFar = false
        private var sizes: NSKeyValueObservation?
        /// The finger moves the chat itself
        private var isFree = false
        private var wasDragged = false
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
                self?.hold()
                self?.look()
            } }
            sizes = scroll.observe(\.contentSize, options: [.old, .new]) { [weak self] _, change in
                let more = Double((change.newValue?.height ?? 0) - (change.oldValue?.height ?? 0))
                MainActor.assumeIsolated { self?.contentGrew(by: more) }
            }
            scroll.panGestureRecognizer.addTarget(self, action: #selector(dragged))
        }

        /// A chat that rode from its end keeps to it, should a picture or a diagram get its real height on the way
        private func contentGrew(by more: Double) {
            if more != 0, isRiding, isAtEnd, !isFree, !isActive, box?.turn == nil, let scroll, let way {
                self.way?.start = max(way.start + more, -Double(scroll.adjustedContentInset.top))
                place()
                #if DEBUG
                Diary.note("grew by \(Int(more))")
                #endif
            }
            look()
        }

        func letGo() {
            watch = nil
            sizes = nil
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(dragged))
        }

        @objc private func dragged(_ pan: UIPanGestureRecognizer) {
            if pan.state == .began { onDrag() }
            if pan.state == .ended { speed = pan.velocity(in: pan.view?.window).y }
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
            guard let old, let scroll else { return }
            if new.turn != nil, new.turn != old.turn {
                (isSent, isFree) = (true, false)
                y = Double(scroll.contentOffset.y)
                waited = 0
                way = (y, 0)
                #if DEBUG
                Diary.note("sent, raised \(Int(new.raised)), offset \(Int(scroll.contentOffset.y)), riding \(isRiding)")
                #endif
            }
            guard old.raised != new.raised else { return }
            if !isRiding { begin(from: old.raised, to: max(new.goal, new.full)) }
            if scroll.isTracking {
                wasDragged = true
            } else if wasDragged {
                // The finger let go of the chat and the keyboard, which now goes up or down
                wasDragged = false
                way = back(in: scroll, from: old.raised)
                // A flick goes on by itself
                if speed > 300 { isFree = true } else { scroll.setContentOffset(scroll.contentOffset, animated: false) }
            }
            place()
        }

        /// The keyboard comes up to this height, and the page has not made room for it yet
        func begin(_ top: Double) {
            attach()
            if !isRiding, let box { begin(from: box.raised, to: top) }
        }

        /// The box leaves its place, or the keyboard
        private func begin(from raised: Double, to top: Double) {
            guard let scroll else { return }
            cover = scroll.adjustedContentInset.bottom - raised
            isRiding = true
            wasDragged = false
            isFree = false
            let now = Double(scroll.contentOffset.y)
            isAtEnd = abs(now - last(of: scroll, raised)) < 3
            if raised < 0.5 {
                isSent = false
                way = (now, share(of: scroll, from: now, to: top))
            } else if isSent {
                // On its way to the top, whatever the box does
                way = (now, 0)
            } else if way.map({ abs($0.start + raised * $0.share - now) > 2 }) ?? true { way = back(in: scroll, from: raised) }
            #if DEBUG
            Diary.note("leaves \(Int(raised)) for \(Int(top)), offset \(Int(now)), cover \(Int(cover)), way \(way.map { "\(Int($0.start)) \(Int($0.share * 100))%" } ?? "none")")
            #endif
        }

        /// Free space below the last message is used up by the box alone. Spread over its whole way, the chat never starts or stops with a jolt.
        private func share(of scroll: UIScrollView, from now: Double, to top: Double) -> Double {
            guard box?.isEmpty == false, top > 1 else { return 0 }
            return min(max((top - max(0, now - end(of: scroll, 0))) / top, 0), 1)
        }

        /// The way down from where the chat is now: with the box, but not past the start or the end of the chat
        private func back(in scroll: UIScrollView, from raised: Double) -> (start: Double, share: Double)? {
            guard raised > 0.5 else { return nil }
            let now = Double(scroll.contentOffset.y), first = -Double(scroll.adjustedContentInset.top)
            let start = min(max(now - raised, first), last(of: scroll, 0))
            return (start, (now - start) / raised)
        }

        /// As far as the chat can be scrolled
        private func last(of scroll: UIScrollView, _ raised: Double) -> Double {
            max(-Double(scroll.adjustedContentInset.top), Double(scroll.contentSize.height) + cover + raised - Double(scroll.bounds.height))
        }

        private var wanted: Double? {
            guard isRiding, !wasDragged, let box, let scroll, !scroll.isTracking else { return nil }
            if isFree {
                // The box takes the end of the chat down with it, also while that still rolls
                let limit = last(of: scroll, box.raised)
                return scroll.contentOffset.y > limit ? limit : nil
            }
            return way.map { $0.start + box.raised * $0.share }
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
                if let scroll { y = Double(scroll.contentOffset.y) }
                look()
                #if DEBUG
                if let scroll { Diary.note("arrives, raised \(Int(box?.raised ?? 0)), offset \(Int(scroll.contentOffset.y)), inset \(Int(scroll.adjustedContentInset.bottom))") }
                #endif
                #if DEBUG
                if let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] {
                    try? links.joined(separator: "\n").write(toFile: folder + "/link.txt", atomically: true, encoding: .utf8)
                }
                links = []
                #endif
            }
        }

        // MARK: To the end

        /// Where the chat glides to: its end, or a sent message that then stays at the top. Nowhere once that is there.
        private func goal(in scroll: UIScrollView) -> Double? {
            let inset = scroll.adjustedContentInset, first = -Double(inset.top)
            guard let box else { return max(first, Double(scroll.contentSize.height + inset.bottom - scroll.bounds.height)) }
            if box.turn != nil {
                guard isSent else { return nil }
                // As far as the free space below it lets it go
                if let view = box.question.view, view.window != nil { return max(first, Double(view.convert(view.bounds, to: scroll).minY) + first - 16) }
                // It is there within a moment, unless the list is scrolled up far: that makes it only on the way down
                if waited < 0.3 { return nil }
            }
            return max(first, end(of: scroll, box.raised))
        }

        #if DEBUG
        private var told = 0.0
        private func tell(_ goal: Double, _ scroll: UIScrollView) {
            guard box?.turn != nil, abs(goal - told) > 2 else { return }
            told = goal
            Diary.note("goal \(Int(goal)), offset \(Int(scroll.contentOffset.y)), content \(Int(scroll.contentSize.height)), marked \(box?.question.view?.window != nil)")
        }
        #endif

        /// A message was sent and the keyboard goes: the chat stays with the box, and the new message comes up at the same time
        private func glideAlong(_ seconds: Double) {
            guard !isFree, !wasDragged, let box, let scroll, !scroll.isTracking, let way, let goal = goal(in: scroll) else { return }
            #if DEBUG
            tell(goal, scroll)
            #endif
            self.way?.start += (goal - way.start - box.raised * way.share) * (1 - exp(-seconds * 9))
            place()
        }

        /// iOS puts a chat that lies at its end back there whenever its content changes size, also when it is told to keep the top.
        /// With a message kept at the top, the growing reply would push that out of sight.
        private func hold() {
            guard let box, box.turn != nil, !isRiding, let scroll, !scroll.isTracking, !scroll.isDragging, !scroll.isDecelerating else { return }
            let now = Double(scroll.contentOffset.y), end = Double(scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            guard abs(now - y) > 1.5, abs(now - end) < 2 else { return }
            #if DEBUG
            Diary.note("held at \(Int(y)), iOS wanted \(Int(now))")
            #endif
            scroll.contentOffset.y = y
            report()
        }

        private var isReporting = false
        /// SwiftUI is in the middle of its own move when it is held, and would go on taking the chat to be where it wanted it
        private func report() {
            guard !isReporting else { return }
            isReporting = true
            Task {
                try? await Task.sleep(for: .milliseconds(50))
                isReporting = false
                if let scroll { scroll.delegate?.scrollViewDidScroll?(scroll) }
            }
        }

        private func step(_ seconds: Double) {
            if isSent { waited += seconds }
            if isRiding { return glideAlong(seconds) }
            guard let scroll, !scroll.isTracking, !scroll.isDecelerating else { return }
            if let box { cover = scroll.adjustedContentInset.bottom - box.raised }
            guard let goal = goal(in: scroll) else { return }
            #if DEBUG
            tell(goal, scroll)
            #endif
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
