import SwiftUI

/// Corner radii. One shape inside another has the outer radius less the gap between them, so both curves share a centre.
enum Corner {
    /// The round send button
    static let control = 22.0
    /// The gap between that button and the edge of the message box
    static let boxGap = 8.0
    static let box = control + boxGap
    /// Bubbles, code, charts, diagrams, steps and other blocks in a chat
    static let block = 22.0
    /// The corner of a bubble that points at its writer
    static let tail = 8.0

    /// Of a screen that has moved this far. At its place it is square and leaves the corners to the screen itself: the two curves never
    /// match to the last pixel, and what lies below showed through. They grow within the first points, behind the corners of the screen,
    /// so that nobody sees it.
    static func moved(_ way: Double, of radius: Double) -> Double {
        let part = min(max(way / 14, 0), 1)
        return radius * (1 - (1 - part) * (1 - part))
    }

    static func inside(_ outer: Double, gap: Double) -> Double { max(4, outer - gap) }
}

/// Asks iOS for the corner radius of this iPhone's screen
struct ScreenCornerReader: View {
    @Binding var radius: Double

    var body: some View {
        GeometryReader { space in
            Color.clear.onChange(of: space.concentricCornerRadii, initial: true) { _, radii in
                let new = radii.map { Double($0.topTrailing) }
                if let new { radius = new }
                #if DEBUG
                report(radii.map { [$0.topTrailing, $0.topLeading, $0.bottomLeading, $0.bottomTrailing] } ?? [-1])
                #endif
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    #if DEBUG
    /// For the tests: what iOS answered, and what the screen itself says
    private func report(_ radii: [CGFloat]) {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        let screen = UIScreen.main.value(forKey: "_displayCornerRadius") as? Double
        try? (radii.map { "\(Double($0))" } + ["\(screen ?? -1)"]).joined(separator: " ").write(toFile: folder + "/corner.txt", atomically: true, encoding: .utf8)
    }
    #endif
}
