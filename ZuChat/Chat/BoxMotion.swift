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

    @ObservationIgnored private var isOpening = false
    /// With this much room under the box the keyboard comes up
    private static let enough = 72.0

    // MARK: Opening the keyboard

    /// True when the keyboard should open now
    func lift(by distance: Double) -> Bool {
        guard !isOpening else { return false }
        still { lift = min(max(0, distance), 260) }
        if lift >= Self.enough { isOpening = true }
        return isOpening
    }

    /// True when a flick should open the keyboard after all
    func endLift(speed: Double) -> Bool {
        if !isOpening, speed > 450 { isOpening = true } else if !isOpening { return drop() }
        Task {
            // With another keyboard connected none comes up here
            try? await Task.sleep(for: .milliseconds(500))
            _ = drop()
        }
        return isOpening
    }

    /// The box gives up its lift as the keyboard fills the space, so that both arrive together
    func keyboardOpens(in seconds: Double) {
        isOpening = false
        withAnimation(.spring(duration: max(seconds, 0.25), bounce: 0)) { lift = 0 }
    }

    private func drop() -> Bool {
        isOpening = false
        if lift > 0 { withAnimation(.spring(duration: 0.35, bounce: 0)) { lift = 0 } }
        return false
    }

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

/// Lifts the message box and everything above it
struct Lifted: ViewModifier {
    let motion: BoxMotion
    func body(content: Content) -> some View { content.padding(.bottom, motion.lift) }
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
