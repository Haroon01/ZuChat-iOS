import SwiftUI

/// The one place that asks iOS to draw 120 times a second. iOS does that by itself only for its own scrolling. Every movement says when it
/// begins and when it is at rest again, and as soon as nothing moves, nothing is asked for: the screen can then slow down.
@MainActor enum Smooth {
    enum Movement { case sidebar, page, times, box, message, chat }

    /// What moves, and how often that began. One that began again is not ended by the time of the one before.
    private static var moving: [Movement: Int] = [:]
    private static var count = 0
    private static let clock = FrameClock("movement")

    static func begins(_ movement: Movement) {
        count += 1
        moving[movement] = count
        clock.start { _ in }
    }

    static func rests(_ movement: Movement) {
        moving[movement] = nil
        if moving.isEmpty { clock.stop() }
    }

    /// For what ends by itself after about this time
    static func runs(_ movement: Movement, for seconds: Double) {
        begins(movement)
        let own = count
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if moving[movement] == own { rests(movement) }
        }
    }
}

/// Calls back before each frame until it is stopped
@MainActor final class FrameClock {
    private final class Target: NSObject {
        var onFrame: (Double) -> Void = { _ in }
        @objc func frame(_ link: CADisplayLink) { onFrame(min(link.targetTimestamp - link.timestamp, 0.05)) }
    }

    private let name: String
    private let target = Target()
    private var link: CADisplayLink?
    private var rate: Float = 0

    init(_ name: String) { self.name = name }

    var isRunning: Bool { link != nil }

    /// Also changes the rate of one that runs
    func start(rate: Float = 120, _ onFrame: @escaping (Double) -> Void) {
        target.onFrame = onFrame
        guard link == nil || rate != self.rate else { return }
        let link = self.link ?? CADisplayLink(target: target, selector: #selector(Target.frame))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate / 2), maximum: rate, preferred: rate)
        if self.link == nil { link.add(to: .main, forMode: .common) }
        (self.link, self.rate) = (link, rate)
        #if DEBUG
        Demo.rate(name, Int(rate))
        #endif
    }

    func stop() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        #if DEBUG
        Demo.rate(name, 0)
        #endif
    }

    isolated deinit { stop() }
}

extension UIView {
    /// Moves it sideways under a finger. `transform` tells every SwiftUI view in it that it moved, in each frame, and with a few long replies
    /// that left a tenth of the frames. Its layer tells nobody. So whoever ends the movement has to set `transform`.
    func slide(_ way: Double) { layer.setAffineTransform(CGAffineTransform(translationX: way, y: 0)) }
}
