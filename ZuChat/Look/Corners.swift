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

    static func inside(_ outer: Double, gap: Double) -> Double { max(4, outer - gap) }
}

/// Asks iOS for the corner radius of this iPhone's screen
struct ScreenCornerReader: View {
    @Binding var radius: Double

    var body: some View {
        GeometryReader { space in
            Color.clear.onChange(of: Self.radius(space), initial: true) { _, new in
                if let new { radius = new }
                #if DEBUG
                report(new)
                #endif
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func radius(_ space: GeometryProxy) -> Double? {
        #if compiler(>=6.4)
        if #available(iOS 27, *) { return space.concentricCornerRadii.map { Double($0.topTrailing) } }
        #endif
        return screenRadius
    }

    /// Builds made with Xcode 26 cannot ask as above
    private static var screenRadius: Double? {
        let key = "_displayCornerRadius"
        guard UIScreen.main.responds(to: NSSelectorFromString(key)) else { return nil }
        return UIScreen.main.value(forKey: key) as? Double
    }

    #if DEBUG
    /// For the tests: what iOS answered, and what the screen itself says
    private func report(_ radius: Double?) {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        try? "\(radius ?? -1) \(Self.screenRadius ?? -1)".write(toFile: folder + "/corner.txt", atomically: true, encoding: .utf8)
    }
    #endif
}
