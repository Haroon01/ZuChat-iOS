import SwiftUI

/// How the bars over the chat list move while it is scrolled.
///
/// The search field and the folders begin below the profile and go up with it. From the top on they leave with the finger, and come
/// back as soon as the list is scrolled up. The bar at the bottom gets small and large again.
@MainActor @Observable final class DrawerBars {
    /// How much of the bar at the top is pushed out of the screen
    private(set) var hidden = 0.0
    /// How far the bar at the top is from the top because of what lies above it
    private(set) var below = 0.0
    /// The bar at the bottom is a small one
    private(set) var isSmall = false
    /// The heights of the bar at the top and of what lies above it in the list
    var height = 0.0
    var profile = 0.0 { didSet { if profile != oldValue { below = max(0, profile - now) } } }
    @ObservationIgnored private var now = 0.0
    /// The way since the finger last turned
    @ObservationIgnored private var way = 0.0
    @ObservationIgnored private var phase = ScrollPhase.idle

    /// How strong the blur below the bar at the top is: nothing lies there at the start of the list
    var blur: Double { min(1, max(0, 1 - (below - 6) / 24)) }

    func scrolls(to new: Double, end: Double) {
        let step = new - now
        now = new
        let gap = max(0, profile - new)
        if below != gap { below = gap }
        // At the start everything is there, and pulling past the start or the end is no scrolling
        if new <= profile {
            if hidden != 0, new <= 0 || phase == .idle { hidden = 0 } else if step < 0 { push(step) }
            if new <= 0 { grow() }
            return
        }
        guard phase != .idle, new < end else { return }
        push(step)
        way = way * step < 0 ? step : way + step
        if way > 24, !isSmall { withAnimation(Self.jelly) { isSmall = true } } else if way < -16 { grow() }
    }

    private func push(_ step: Double) {
        let new = min(max(hidden + step, 0), height)
        if new != hidden { hidden = new }
    }

    func changes(to new: ScrollPhase) {
        phase = new
        guard new == .idle else { return }
        way = 0
        // Never stays halfway
        if hidden > 0, hidden < height { withAnimation(.snappy) { hidden = hidden > height / 2 && now > profile + height ? height : 0 } }
    }

    func grow() {
        way = min(way, 0)
        if isSmall { withAnimation(Self.jelly) { isSmall = false } }
    }

    /// Everything is there again
    func reset() {
        grow()
        if hidden != 0 { withAnimation(.snappy) { hidden = 0 } }
    }

    static let jelly = Animation.spring(duration: 0.48, bounce: 0.38)
}

/// The search field and the folders over the list, and the blur behind them. Only this is done again while the list is scrolled.
struct DrawerTop<Content: View>: View {
    @Environment(\.theme) private var theme
    let bars: DrawerBars
    /// Of the status bar
    let inset: Double
    @ViewBuilder let content: Content
    /// How far the blur fades out below the bar
    private static var tail: Double { 26 }

    var body: some View {
        content
            .onGeometryChange(for: Double.self) { $0.size.height } action: { bars.height = $0 }
            .opacity(bars.height > 0 ? 1 - min(1, bars.hidden / bars.height * 1.4) : 1)
            .allowsHitTesting(bars.hidden < 8)
            .accessibilityHidden(bars.height > 0 && bars.hidden >= bars.height)
            .padding(.top, inset)
            .background(alignment: .bottom) {
                Fade(color: theme.drawer)
                    .frame(height: inset + bars.height * 2 + Self.tail)
                    .offset(y: Self.tail)
                    .opacity(bars.blur)
                    .allowsHitTesting(false)
            }
            .offset(y: bars.below - bars.hidden)
    }
}

/// Blurs what is behind it, down to its lower end, where that runs out. The one that iOS puts behind bars fades from the top on, so
/// that the text of the list ran through the folders.
private struct Fade: View {
    let color: Color

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            color.opacity(0.66)
        }
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.75), location: 0.35), .init(color: .black.opacity(0.25), location: 0.7), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 40)
            }
        }
    }
}
