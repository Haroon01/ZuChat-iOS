import SwiftUI
import ZuChatCore

/// How the message box is moved: by a finger, by the keyboard, and stretched over the chat.
/// The stage moves it up and down as a layer; only stretching is up to SwiftUI.
@MainActor @Observable final class BoxMotion {
    /// Moves the box, and the chat with it
    @ObservationIgnored weak var stage: StageController?
    /// The strip at the bottom of the screen that belongs to iOS
    var floor = 34.0
    /// 0 is the normal box and 1 fills the screen up to the top bar
    private(set) var stretch = 0.0 { didSet { stage?.covers(label: stretch > 0.05) } }
    /// How much taller the box can get: up to the bar at the top, from where it lies now
    private(set) var room = 0.0
    /// How high the page is between that bar and the place of the box
    @ObservationIgnored var space: () -> Double = { 0 }
    /// Without what it was stretched
    @ObservationIgnored private var height = 0.0
    private(set) var isExpanded = false
    /// Goes up after every stretch that is not made by a finger. Whatever changes with the box reads this too: iOS can draw a view in the
    /// middle of such a change, with the old value, and then takes the change as done.
    private(set) var changes = 0
    /// The arrow above the box, and how often it was tapped
    var showsEnd = false
    private(set) var jumps = 0
    func jump() { jumps += 1 }
    /// The sent message that is on its way from the box to its place in the chat
    var flying: ID?
    /// Where the message is typed
    @ObservationIgnored weak var text: UITextView?

    // MARK: The keyboard

    /// How far the keyboard reaches over the bottom of the page, or will in a moment
    @ObservationIgnored private(set) var keyboard = 0.0
    /// How high the keyboard was the last time, which is where a lifted box ends
    @ObservationIgnored private(set) var full = UserDefaults.standard.object(forKey: "keyboardHeight") as? Double ?? 302
    /// The keyboard was asked for and has not come yet
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var turn = 0
    /// A finger lifts the box
    @ObservationIgnored private var isHeld = false
    @ObservationIgnored private var origin = 0.0
    /// The keyboard was there already, which the box cannot go below
    @ObservationIgnored private var least = 0.0
    /// How iOS moves the keyboard
    private static let likeKeyboard = UISpringTimingParameters(mass: 3, stiffness: 1000, damping: 500, initialVelocity: .zero)

    var isLifted: Bool { (stage?.lift ?? 0) > 1 || stage?.isGliding == true }

    /// A finger takes the box, also while that still moves
    func beginLift() {
        stage?.hold()
        origin = stage?.lift ?? 0
        least = keyboard
        isHeld = true
    }

    /// Where the box lies on the keyboard, also before that is there
    private var top: Double { keyboard > 0 ? keyboard : full }

    /// How far the box can be pulled past the keyboard, heavier the further it goes
    private static let slack = 240.0

    /// From the bottom the box follows the finger up to its place on the keyboard, and only gives way a little from there on.
    /// Once the keyboard is open, it gets taller. True when the keyboard should open now.
    func lift(by distance: Double) -> Bool {
        let way = max(least, origin + distance)
        if least > 0 {
            stage?.place(min(way, top))
            if way > top || stretch > 0 {
                measure(above: top)
                if room > 0 { still { stretch = min(max(0, (way - top) / room), 1) } }
            }
        } else { stage?.place(way > top ? top + Self.slack * (1 - exp(-(way - top) / Self.slack)) : way) }
        if way >= full - 1, !isOpening, keyboard == 0 { return open() }
        return false
    }

    /// True when the keyboard should open, false when it should close, and nil when it stays as it is
    func endLift(speed: Double) -> Bool? {
        isHeld = false
        let lift = stage?.lift ?? 0
        // Only from the open keyboard, where a flick is enough
        let grows = least > 0 && (speed > 100 || (stretch > 0.2 && speed > -300))
        let opens = least > 0 || speed > 350 || (lift > 60 && speed > (isOpening || keyboard > 0 ? -350 : -100))
        let end = opens ? top : 0, way = end - lift
        stage?.glide(to: end, UISpringTimingParameters.arriving(speed: abs(way) > 1 ? speed / way : 0))
        if opens { settles() }
        // Starts before the keyboard does, which keeps the app busy for a moment
        CATransaction.flush()
        if grows || stretch > 0 { expand(grows) }
        if opens { return isOpening || keyboard > 0 ? nil : open() }
        let wasOpen = isOpening || keyboard > 0
        isOpening = false
        turn += 1
        return wasOpen ? false : nil
    }

    private func open() -> Bool {
        isOpening = true
        // The first keyboard after a start can take long, and holds up the app meanwhile: the second wait only begins after that
        after(0.9) { self.after(2) { self.drop() } }
        return true
    }

    /// The keyboard did not come
    private func drop() {
        isOpening = false
        guard keyboard == 0, !isHeld else { return }
        stage?.glide(to: 0, UISpringTimingParameters.arriving(speed: 0))
        if isExpanded { expand(true) }
    }

    /// The keyboard goes to a new height, 0 when it closes
    func keyboardMoves(to height: Double) {
        if height > 100, height != full {
            full = height
            UserDefaults.standard.set(height, forKey: "keyboardHeight")
        }
        #if DEBUG
        Diary.note("moves to \(Int(height)), lift \(Int(stage?.lift ?? 0)), held \(isHeld)")
        #endif
        keyboard = height
        if height > 0 {
            isOpening = false
            turn += 1
        }
        settles()
        if isExpanded {
            withAnimation(.interpolatingSpring(mass: 3, stiffness: 1000, damping: 500)) { measure() }
            remind(.interpolatingSpring(mass: 3, stiffness: 1000, damping: 500))
        }
        // Under a finger it stays there, and a box that is on its way there already just goes on
        guard !isHeld, height > 0 || !isOpening, let stage, stage.lift != height else { return }
        stage.glide(to: height, Self.likeKeyboard)
        // Together with the keyboard, not only once the chat has been laid out for what else has changed
        CATransaction.flush()
    }

    /// A small line at the top of the box while it lies on the keyboard: it can be swiped up from there
    private(set) var showsHandle = false
    @ObservationIgnored private var settling: Task<Void, Never>?

    /// The line comes once the box has reached the keyboard, and goes as soon as that does
    private func settles() {
        settling?.cancel()
        guard keyboard > 0 else {
            if showsHandle { showsHandle = false }
            return
        }
        guard !showsHandle else { return }
        settling = Task {
            try? await Task.sleep(for: .seconds(0.4))
            // Under the finger that brought it there it is not settled yet
            if !Task.isCancelled, keyboard > 0, !isHeld { showsHandle = true }
        }
    }

    /// The keyboard is under a finger
    func keyboardFollows(_ height: Double) {
        guard height != keyboard || height != stage?.lift else { return }
        keyboard = height
        stage?.place(height)
    }

    /// Until a moment after a finger moved the box. iOS takes a swipe that begins at the cursor for a hold, and would show its menu.
    @ObservationIgnored private(set) var isSwiped = false
    @ObservationIgnored private var touches = 0
    @ObservationIgnored private let clock = FrameClock()
    /// iOS draws 120 times a second only for its own scrolling unless it is asked to
    func isTouched(_ on: Bool) {
        touches += 1
        isSwiped = true
        if !on {
            let own = touches
            Task {
                try? await Task.sleep(for: .seconds(0.8))
                if own == touches { isSwiped = false }
            }
        }
        if on { clock.start { _ in } } else { clock.stop() }
        #if DEBUG
        stage?.watch(on)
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

    /// Has everything read again, in the same way as the change before. Nothing happens to those that know it already.
    private func remind(_ animation: Animation) { DispatchQueue.main.async { withAnimation(animation) { self.changes += 1 } } }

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
    /// The other way round
    nonisolated static func height(for gap: Double) -> Double { gap > 66 ? gap - 6 : gap / 1.1 }

    // MARK: Growing

    /// The box without what it was stretched has this height, as with more text or a picture in it
    func sized(_ new: Double) {
        guard abs(new - height) > 0.5 else { return }
        height = new
        if isExpanded { measure() }
    }

    private func measure() { measure(above: isOpening ? top : keyboard) }
    private func measure(above keyboard: Double) { room = max(0, space() - height - Self.gap(max(0, keyboard))) }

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

/// The text takes whatever height the box has left for it
struct FillsBox: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: size.width, height: max(size.height, proposal.height ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Lets a taller box reach up over the chat, and makes the glass more solid under more text
struct ReachesUp: ViewModifier {
    @Environment(\.theme) private var theme
    let motion: BoxMotion

    func body(content: Content) -> some View {
        let _ = motion.changes
        Reaching(extra: motion.stretch * motion.room) {
            content
                .background(theme.background.opacity(0.55 * motion.stretch), in: .rect(cornerRadius: Corner.box))
                // Not interactive: that glass stretches under a finger by itself, against the finger that moves the box
                .glassEffect(theme.glass, in: .rect(cornerRadius: Corner.box))
        }
    }

    /// For everything around it the box always has its usual height. What it was stretched is known here alone, so that the chat, which
    /// makes room for the box, never hears of it: with two places that cancelled each other out, iOS could draw one a moment before the other.
    private struct Reaching: Layout {
        var extra: Double
        var animatableData: Double { get { extra } set { extra = newValue } }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let height: CGFloat? = extra > 0 ? bounds.height + extra : nil
            subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
        }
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
