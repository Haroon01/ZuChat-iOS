import SwiftUI

/// How the message box is moved by a finger: lifted before the keyboard opens, and stretched over the chat
@MainActor @Observable final class BoxMotion {
    /// The box is this far above its place while a swipe up is about to open the keyboard
    private(set) var lift = 0.0
    /// 0 is the normal box and 1 fills the screen up to the top bar
    private(set) var stretch = 0.0
    /// How much taller the box can get
    var room = 0.0
    private(set) var isExpanded = false

    /// How far the keyboard reaches over the bottom of the page
    private(set) var keyboard = 0.0

    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var turn = 0
    /// How high the keyboard was the last time, which is where a lifted box ends
    @ObservationIgnored private var full = UserDefaults.standard.object(forKey: "keyboardHeight") as? Double ?? 302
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
        withAnimation(.interpolatingSpring(duration: 0.36, bounce: 0, initialVelocity: min(max(speed / left, 0), 20))) { lift = full }
        return open()
    }

    private func open() -> Bool {
        isOpening = true
        after(0.9) { self.drop() }
        return true
    }

    /// The keyboard goes to a new height, 0 when it closes
    func keyboardMoves(to height: Double) {
        if height > 100, height != full {
            full = height
            UserDefaults.standard.set(height, forKey: "keyboardHeight")
        }
        withAnimation(Self.likeKeyboard) { keyboard = height }
        if height == 0 { if !isOpening { drop() } } else { after(0.6) { self.drop() } }
    }

    /// The keyboard is under a finger
    func keyboardFollows(_ height: Double) { if height != keyboard { still { keyboard = height } } }

    /// With the keyboard open nothing moves here, as the box lies on the higher of the two
    private func drop() {
        isOpening = false
        if lift > 0 { withAnimation(.spring(duration: 0.35, bounce: 0)) { lift = 0 } }
    }

    private func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        turn += 1
        let own = turn
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if own == turn { action() }
        }
    }

    // MARK: Under a finger on the chat

    /// The space that the chat keeps free for the box, at least
    private(set) var held = 0.0
    /// What the box and the keyboard take now
    @ObservationIgnored var taken = 0.0

    /// While a finger moves the chat, a box that goes down with the keyboard must not move the chat too
    func hold() { still { held = taken } }
    func letGo() { if held > 0 { withAnimation(.spring(duration: 0.35, bounce: 0)) { held = 0 } } }

    // MARK: Growing

    func expand(_ open: Bool) {
        isExpanded = open
        withAnimation(.spring(duration: 0.45, bounce: 0)) { stretch = open ? 1 : 0 }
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
    func body(content: Content) -> some View { content.modifier(Raised(lift: motion.lift, keyboard: motion.keyboard)) }

    private struct Raised: ViewModifier, Animatable {
        var lift: Double
        var keyboard: Double
        var animatableData: AnimatablePair<Double, Double> {
            get { AnimatablePair(lift, keyboard) }
            set { (lift, keyboard) = (newValue.first, newValue.second) }
        }

        /// Lies on the keyboard, or as high as it was lifted: a keyboard that comes up under a lifted box does not move it
        func body(content: Content) -> some View { content.padding(.bottom, 2 + max(0, lift, keyboard) + min(6, max(0, lift, keyboard) / 10)) }
    }
}

/// Keeps the space of the box from shrinking while the chat is held. The box itself lies at the bottom of it.
struct Reserved: ViewModifier {
    let motion: BoxMotion

    func body(content: Content) -> some View {
        AtLeast(height: motion.held) { content.onGeometryChange(for: Double.self) { $0.size.height } action: { motion.taken = $0 } }
    }

    private struct AtLeast: Layout {
        var height: Double
        var animatableData: Double { get { height } set { height = newValue } }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let size = subviews.first?.sizeThatFits(proposal) ?? .zero
            return CGSize(width: size.width, height: max(size.height, height))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

/// Makes the text taller by what the box has grown
struct Stretched: ViewModifier {
    let motion: BoxMotion
    func body(content: Content) -> some View { Taller(extra: motion.stretch * motion.room) { content } }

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
        content
            .background(theme.background.opacity(0.55 * motion.stretch), in: .rect(cornerRadius: Corner.box))
            .glassEffect(theme.glass.interactive(), in: .rect(cornerRadius: Corner.box))
            .padding(.top, -max(0, motion.stretch * motion.room))
    }
}
