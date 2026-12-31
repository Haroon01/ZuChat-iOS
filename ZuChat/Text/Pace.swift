import SwiftUI

/// Lets text that arrives in bursts flow in at an even speed, with the newest letters fading in
@MainActor @Observable final class Pace {
    /// What can be seen of the text so far, or nil when that is all of it
    private(set) var shown: String?
    /// This many letters at the end are still fading in
    private(set) var tail = 0

    /// Letters appeared
    @ObservationIgnored var onLetters: @MainActor () -> Void = {}
    /// Its end is below the screen, where nobody sees the letters come in
    @ObservationIgnored var isUnseen: @MainActor () -> Bool = { false }
    @ObservationIgnored private var waited = 0.0
    @ObservationIgnored private var target = ""
    @ObservationIgnored private var isWriting = false
    @ObservationIgnored private var end = 0
    @ObservationIgnored private var letters = 0.0
    @ObservationIgnored private var speed = 60.0
    @ObservationIgnored private var fading = 0.0
    @ObservationIgnored private let clock = FrameClock()

    /// Text already long when it is first seen, as in a chat opened during a reply, is shown at once
    private static let head = 300
    private static let longestTail = 16.0

    func follow(_ text: String, isWriting: Bool) {
        let isNew = !self.isWriting && shown == nil
        guard isWriting || shown != nil else { return }
        if UIAccessibility.isReduceMotionEnabled {
            if isWriting, !text.isBlank { onLetters() }
            return stop()
        }
        if isNew {
            end = text.utf8.count > Self.head ? text.utf8.count : 0
            speed = 60
        } else if !text.hasPrefix(target) {
            // Another text, as when a request is tried again
            end = isWriting ? min(end, text.commonPrefix(with: target).utf8.count) : text.utf8.count
        }
        self.isWriting = isWriting
        target = text
        show()
        clock.start { [weak self] in self?.step($0) }
    }

    func stop() {
        clock.stop()
        isWriting = false
        shown = nil
        tail = 0
    }

    private func step(_ seconds: Double) {
        let left = target.utf8.count - end
        if left > 0, isUnseen() {
            // Now and then is enough: each time, the whole reply is laid out again
            waited += seconds
            guard waited > 0.3 else { return }
            waited = 0
            fading = 0
            end = target.utf8.count
            show()
        } else if left > 0 {
            // Always about a third of a second behind, however fast the model writes
            speed += (max(45, Double(left) / 0.33) - speed) * min(1, seconds * 8)
            letters += speed * seconds
            let count = Int(letters)
            letters -= Double(count)
            fading = min(Self.longestTail, fading + Double(count))
            if count > 0 {
                let start = target.utf8.index(target.startIndex, offsetBy: end)
                let new = target.index(start, offsetBy: count, limitedBy: target.endIndex) ?? target.endIndex
                let hasWords = !target[start..<new].allSatisfy(\.isWhitespace)
                end = target.utf8.distance(from: target.startIndex, to: new)
                show()
                if hasWords, isWriting { onLetters() }
            }
        } else {
            fading = max(0, fading - seconds * 60)
            if fading == 0, tail == 0 {
                clock.stop()
                if !isWriting { shown = nil }
            }
        }
        if tail != Int(fading) { tail = Int(fading) }
    }

    private func show() {
        let text = String(target[..<target.utf8.index(target.startIndex, offsetBy: end)])
        if text != shown { shown = text }
    }
}

/// Calls back before each frame until it is stopped
@MainActor final class FrameClock {
    private final class Target: NSObject {
        var onFrame: (Double) -> Void = { _ in }
        @objc func frame(_ link: CADisplayLink) { onFrame(min(link.targetTimestamp - link.timestamp, 0.05)) }
    }

    private let target = Target()
    private var link: CADisplayLink?

    func start(rate: Float = 120, _ onFrame: @escaping (Double) -> Void) {
        target.onFrame = onFrame
        guard link == nil else { return }
        let link = CADisplayLink(target: target, selector: #selector(Target.frame))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate / 2), maximum: rate, preferred: rate)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    isolated deinit { link?.invalidate() }
}
