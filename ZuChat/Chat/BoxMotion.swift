import SwiftUI

/// How the message box is moved by a finger: lifted before the keyboard opens, and stretched over the chat
@MainActor @Observable final class BoxMotion {
    /// The box is this far above its place while a swipe up is about to open the keyboard
    private(set) var lift = 0.0
    /// 0 is the normal box and 1 fills the screen up to the top bar
    private(set) var stretch = 0.0
    /// How much taller the box can get: up to the bar at the top, from where it lies now
    private(set) var room = 0.0
    /// How high the page is between that bar and the place of the box
    @ObservationIgnored var space: () -> Double = { 0 }
    /// Without what it was stretched
    @ObservationIgnored private var height = 0.0
    private(set) var isExpanded = false

    /// How far the keyboard reaches over the bottom of the page
    private(set) var keyboard = 0.0
    /// What the chat keeps free for the keyboard. Changes only when the keyboard goes somewhere, never with a finger:
    /// the whole chat is laid out again for it.
    private(set) var reserved = 0.0
    /// Goes up after every change that is not made by a finger. Whatever moves with the box reads this too: iOS can draw a view in the
    /// middle of such a change, with the old value, and then takes the change as done. The box stayed behind the keyboard that way.
    private(set) var changes = 0
    /// The arrow above the box, which moves with it, and how often it was tapped
    var showsEnd = false
    private(set) var jumps = 0
    func jump() { jumps += 1 }

    /// The keyboard is about to come up to this height
    @ObservationIgnored var onRise: (Double) -> Void = { _ in }
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var turn = 0
    /// How high the keyboard was the last time, which is where a lifted box ends
    @ObservationIgnored private(set) var full = UserDefaults.standard.object(forKey: "keyboardHeight") as? Double ?? 302
    /// How iOS moves the keyboard
    private static let likeKeyboard = Animation.interpolatingSpring(mass: 3, stiffness: 1000, damping: 500)

    // MARK: The keyboard

    /// The box follows the finger until there is room for the whole keyboard, which then fills that room.
    /// True when it should open now.
    func lift(by distance: Double) -> Bool {
        guard !isOpening else { return false }
        let way = max(0, distance)
        still { lift = way <= full ? way : full + (1 - 1 / ((way - full) / 90 + 1)) * 40 }
        if lift >= full - 1 { return open() }
        return false
    }

    /// True when the keyboard should open: the box goes the rest of the way ahead of it
    func endLift(speed: Double) -> Bool {
        guard !isOpening else { return false }
        guard speed > 350 || (lift > 60 && speed > -100) else {
            drop()
            return false
        }
        let left = max(full - lift, 1)
        let spring = Animation.interpolatingSpring(duration: 0.36, bounce: 0, initialVelocity: min(max(speed / left, 0), 20))
        withAnimation(spring) { lift = full }
        remind(spring)
        return open()
    }

    private func open() -> Bool {
        isOpening = true
        // The first keyboard after a start can take long, and holds up the app meanwhile: the second wait only begins after that
        after(0.9) { self.after(2) { self.drop() } }
        return true
    }

    /// The keyboard goes to a new height, 0 when it closes
    func keyboardMoves(to height: Double) {
        if height > 100, height != full {
            full = height
            UserDefaults.standard.set(height, forKey: "keyboardHeight")
        }
        // The chat is laid out once: before the box goes up, and after it came down. In between nothing but layers move.
        if height > reserved {
            // iOS moves the chat along when it gets this room, so the chat has to know its place before
            onRise(height)
            still { reserved = height }
        }
        #if DEBUG
        Diary.note("moves to \(Int(height)), reserved \(Int(reserved)), lift \(Int(lift))")
        #endif
        withAnimation(Self.likeKeyboard, completionCriteria: .removed) {
            keyboard = height
            if isExpanded { measure() }
        } completion: {
            if self.keyboard == height, self.reserved != height {
                self.still { self.reserved = height }
                self.remind(nil)
            }
        }
        remind(Self.likeKeyboard)
        if height == 0 { if !isOpening { drop() } } else { after(0.6) { self.drop() } }
    }

    /// The keyboard is under a finger
    func keyboardFollows(_ height: Double) { if height != keyboard { still { keyboard = height } } }

    @ObservationIgnored private let clock = FrameClock()
    /// iOS draws 120 times a second only for its own scrolling unless it is asked to
    func isTouched(_ on: Bool) {
        if on { clock.start { _ in } } else { clock.stop() }
        #if DEBUG
        if on { meter.start() } else {
            Task {
                try? await Task.sleep(for: .seconds(0.8))
                meter.stop()
            }
        }
        #endif
    }

    #if DEBUG
    @ObservationIgnored private let meter = WorkMeter()
    #endif

    /// With the keyboard open nothing moves here, as the box lies on the higher of the two
    private func drop() {
        isOpening = false
        guard lift > 0 else { return }
        let spring = Animation.spring(duration: 0.35, bounce: 0)
        withAnimation(spring) { lift = 0 }
        remind(spring)
    }

    /// Has everything read again, in the same way as the change before. Nothing happens to those that know it already.
    private func remind(_ animation: Animation?) {
        DispatchQueue.main.async { if let animation { withAnimation(animation) { self.changes += 1 } } else { self.still { self.changes += 1 } } }
    }

    private func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        turn += 1
        let own = turn
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if own == turn { action() }
        }
    }

    /// The keyboard needs some air under the box
    nonisolated static func gap(_ height: Double) -> Double { height + min(6, height / 10) }

    // MARK: Growing

    /// The box without what it was stretched has this height, as with more text or a picture in it
    func sized(_ new: Double) {
        guard abs(new - height) > 0.5 else { return }
        height = new
        if isExpanded { measure() }
    }

    private func measure() { room = max(0, space() - height - Self.gap(max(0, keyboard))) }

    func expand(_ open: Bool) {
        if open { measure() }
        isExpanded = open
        let spring = Animation.spring(duration: 0.45, bounce: 0)
        withAnimation(spring) { stretch = open ? 1 : 0 }
        remind(spring)
    }

    func shrink(by distance: Double) {
        guard room > 0 else { return }
        still { stretch = min(max(0, 1 - distance / room), 1) }
    }

    func endShrink(speed: Double) {
        guard room > 0 else { return expand(false) }
        // A short pull or a flick is enough, unless the finger moves back up
        expand(speed < -100 || (stretch > 0.8 && speed < 300))
    }

    private func still(_ change: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

/// Puts the message box on the keyboard, or as high as a finger lifts it
struct Lifted: ViewModifier {
    let motion: BoxMotion
    func body(content: Content) -> some View {
        let _ = motion.changes
        content.modifier(Raised(lift: motion.lift, keyboard: motion.keyboard))
    }

    private struct Raised: ViewModifier, Animatable {
        var lift: Double
        var keyboard: Double
        var animatableData: AnimatablePair<Double, Double> {
            get { AnimatablePair(lift, keyboard) }
            set { (lift, keyboard) = (newValue.first, newValue.second) }
        }

        /// Lies on the keyboard, or as high as it was lifted: a keyboard that comes up under a lifted box does not move it
        func body(content: Content) -> some View { content.padding(.bottom, 2).offset(y: -BoxMotion.gap(max(0, lift, keyboard))) }
    }
}

/// Keeps space for the box and for a settled keyboard. The box only moves over it, which costs nothing.
struct Reserved: ViewModifier {
    let motion: BoxMotion
    func body(content: Content) -> some View {
        let _ = motion.changes
        content.padding(.top, BoxMotion.gap(max(0, motion.reserved)))
    }
}

/// Makes the text taller by what the box has grown
struct Stretched: ViewModifier {
    let motion: BoxMotion
    func body(content: Content) -> some View {
        let _ = motion.changes
        Taller(extra: motion.stretch * motion.room) { content }
    }

    private struct Taller: Layout {
        var extra: Double
        var animatableData: Double { get { extra } set { extra = newValue } }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
            return CGSize(width: size.width, height: size.height + max(0, extra))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// Lets a taller box reach over the chat, which keeps its place, and makes the glass more solid under more text
struct ReachesUp: ViewModifier {
    @Environment(\.theme) private var theme
    let motion: BoxMotion

    func body(content: Content) -> some View {
        let _ = motion.changes
        content
            .background(theme.background.opacity(0.55 * motion.stretch), in: .rect(cornerRadius: Corner.box))
            // Not interactive: that glass stretches under a finger by itself, against the finger that moves the box
            .glassEffect(theme.glass, in: .rect(cornerRadius: Corner.box))
            .padding(.top, -max(0, motion.stretch * motion.room))
    }
}

#if DEBUG
/// For the tests: how long the app works on each frame while the box moves, in milliseconds
@MainActor private final class WorkMeter {
    private var observer: CFRunLoopObserver?
    private var begin = 0.0
    private var times: [Double] = []

    func start() {
        guard observer == nil, ProcessInfo.processInfo.environment["ZUCHAT_OUT"] != nil else { return }
        (begin, times) = (0, [])
        let moments = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        // Last, so that the drawing is part of it
        observer = CFRunLoopObserverCreateWithHandler(nil, moments, true, .max) { [weak self] _, moment in
            let wakes = moment == .afterWaiting, now = CACurrentMediaTime()
            MainActor.assumeIsolated {
                guard let self else { return }
                if wakes { self.begin = now } else if self.begin > 0 { self.times.append((now - self.begin) * 1000) }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func stop() {
        guard let observer, let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = nil
        let sorted = times.sorted()
        guard sorted.count > 10 else { return }
        let text = String(format: "%d frames, middle %.1f ms, slowest tenth from %.1f ms, slowest %.1f ms, %d over 8.3 ms",
                          sorted.count, sorted[sorted.count / 2], sorted[sorted.count * 9 / 10], sorted[sorted.count - 1], sorted.count { $0 > 8.3 })
        try? text.write(toFile: folder + "/work.txt", atomically: true, encoding: .utf8)
    }
}
#endif

#if DEBUG
/// What happened around the message box and when, for the tests
@MainActor enum Diary {
    private static var lines: [String] = []

    static func note(_ text: String) {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        lines.append("\(Int(CACurrentMediaTime() * 1000) % 1_000_000) \(text)")
        try? lines.suffix(80).joined(separator: "\n").write(toFile: folder + "/diary.txt", atomically: true, encoding: .utf8)
    }
}
#endif
