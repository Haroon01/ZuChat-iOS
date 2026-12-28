import SwiftUI

/// Whether the bar below the chat list is a small one, which it is while the list is scrolled down
@MainActor @Observable final class DrawerBars {
    private(set) var isSmall = false
    /// The assistants come out of the bar, whose buttons are one piece of glass meanwhile
    private(set) var isGathered = false
    @ObservationIgnored private var now = 0.0
    /// The way since the finger last turned
    @ObservationIgnored private var way = 0.0
    @ObservationIgnored private var phase = ScrollPhase.idle

    func scrolls(to new: Double, end: Double) {
        let step = new - now
        now = new
        // At the start everything is there, and pulling past the start or the end is no scrolling
        if new <= 0 { return grow() }
        guard phase != .idle, new < end else { return }
        way = way * step < 0 ? step : way + step
        if way > 24, !isSmall { withAnimation(Self.jelly) { isSmall = true } } else if way < -16 { grow() }
    }

    func changes(to new: ScrollPhase) {
        phase = new
        if new == .idle { way = 0 }
    }

    func grow() {
        way = min(way, 0)
        if isSmall { withAnimation(Self.jelly) { isSmall = false } }
    }

    func gather(_ on: Bool) {
        guard on != isGathered else { return }
        withAnimation(Self.jelly) { isGathered = on }
    }

    static let jelly = Animation.spring(duration: 0.48, bounce: 0.38)
}
