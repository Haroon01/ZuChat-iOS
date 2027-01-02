import UIKit

/// The ghost of an empty temporary chat. Its eyes follow the text cursor and show how it feels, as in docs/ghost-mockup.html.
final class GhostView: UIView {
    enum Mood { case calm, worried, surprised, bored, beaming, sad }

    /// The size of the eyes, how their upper ends lean towards each other and how the whole ghost leans, in degrees, and where the face is
    private struct Face: Equatable {
        var wide = 1.0, open = 1.0, slant = 0.0, tilt = 0.0, x = 0.0, y = 0.0

        init(_ mood: Mood) {
            switch mood {
            case .calm, .beaming: break
            case .worried: (wide, open, slant, tilt) = (1.05, 1.1, 24, -5)
            case .surprised: (wide, open, y) = (1.5, 1.35, -2)
            case .bored: (wide, open, tilt, y) = (1.15, 0.32, 6, 1)
            case .sad: (wide, open, slant, tilt, y) = (1.3, 0.5, -30, 4, 5)
            }
        }

        mutating func approach(_ goal: Face, _ share: Double) {
            for part in [\Face.wide, \.open, \.slant, \.tilt, \.x, \.y] { self[keyPath: part] += (goal[keyPath: part] - self[keyPath: part]) * share }
        }
    }

    private enum Way { case up, away }

    /// Where the text cursor is in the window, while something is being typed
    var cursor: () -> CGPoint? = { nil }
    private let clock = FrameClock("ghost")
    private var face = Face(.calm) { didSet { if face != oldValue { setNeedsDisplay() } } }
    private var lid = 1.0 { didSet { if lid != oldValue { setNeedsDisplay() } } }
    private var mood = Mood.calm { didSet { if mood != oldValue { setNeedsDisplay() } } }
    private var feels = Mood.calm
    private var time = 0.0, idle = 0.0, feelsUntil = 0.0, blinksAt = 2.5, blinksAgain = false
    private var way: Way?, wayTime = 0.0, onGone: () -> Void = {}

    static let size = CGSize(width: 56, height: 68)

    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { Self.size }

    static var isStill: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Moves only while it can be seen
    var isAwake = false { didSet { wake() } }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        wake()
    }

    private func wake() {
        if isAwake, window != nil, !Self.isStill {
            return run()
        }
        clock.stop()
        // Nothing takes it to the end of its way now
        if way != nil { arrive() }
    }

    /// As often as what it does needs. Left alone for a while it stays as it is, and the screen can rest.
    private func run() {
        let isLively = idle < 1.5 || time < feelsUntil
        if way == nil, idle > Self.patience, lid == 1, abs(sin(time * 1.9)) < 0.1 { return clock.stop() }
        clock.start(rate: way != nil ? 120 : isLively ? 60 : 30) { [weak self] in self?.tick($0) }
    }
    private static let patience = 20.0

    // MARK: What it notices

    func typed(_ old: String, _ new: String) {
        idle = 0
        defer { wake() }
        // Sent, or taken along to another chat
        guard !new.isEmpty else { return }
        if new.count < old.count {
            feel(.worried, 1.1)
        } else if new.last(where: { !$0.isWhitespace }) == "!" || new.count > 140 && old.count <= 140 {
            feel(.surprised, 1.4)
        } else if feels != .surprised { feelsUntil = 0 }
    }

    private func feel(_ mood: Mood, _ seconds: Double) { (feels, feelsUntil) = (mood, time + seconds) }

    /// Beams, ducks a little and is gone
    func shootsUp(then done: @escaping () -> Void) {
        (way, wayTime, onGone) = (.up, 0, done)
        wake()
    }

    /// Looks sad as it floats away
    func floatsAway(then done: @escaping () -> Void) { (way, wayTime, onGone, face) = (.away, 0, done, Face(.sad)) }

    /// Back at its place
    func comes() {
        (way, alpha, transform, face, idle, feelsUntil) = (nil, 1, .identity, Face(.calm), 0, 0)
        wake()
    }

    // MARK: Moving

    private func tick(_ passed: Double) {
        time += passed
        idle += passed
        mood = switch way {
        case .up: .beaming
        case .away: .sad
        case nil: time < feelsUntil ? feels : idle > 7 ? .bored : .calm
        }
        var goal = Face(mood)
        if mood == .bored {
            goal.x = 4 * sin(time * 0.7)
        } else if way == nil, let cursor = cursor(), let superview {
            let own = superview.convert(center, to: nil), x = cursor.x - own.x, y = cursor.y - own.y, far = max(hypot(x, y), 1)
            goal.x += 5 * x / far * min(1, abs(x) / 60)
            goal.y += 4 * y / far
        }
        face.approach(goal, 1 - exp(-passed * 13))
        blink()
        move(passed)
        // Not once it is gone, which stops it
        if clock.isRunning { run() }
    }

    private func blink() {
        let since = time - blinksAt
        guard since >= 0 else { return }
        lid = min(1, max(0.08, abs(since / 0.08 - 1)))
        guard since > 0.16 else { return }
        lid = 1
        blinksAgain = !blinksAgain && Double.random(in: 0...1) < 0.25
        blinksAt = time + (blinksAgain ? 0.12 : .random(in: 2.5...6))
    }

    private func move(_ passed: Double) {
        var lift = 0.0, stretch = 1.0, fade = 1.0, isGone = false
        wayTime += passed
        switch way {
        case .up:
            let part = (wayTime - 0.24) / 0.5
            if part < 0 {
                stretch = 1 - 0.14 * sin(wayTime / 0.24 * .pi / 2)
            } else {
                // Past the top of the screen
                let far = (superview?.convert(center, to: nil).y ?? 400) + bounds.height
                (lift, stretch, fade) = (-far * pow(min(part, 1), 3), 0.86 + 0.34 * min(1, part * 2), part < 0.75 ? 1 : max(0, 4 - part * 4))
                isGone = part >= 1
            }
        case .away:
            let part = min(wayTime / 1.15, 1)
            (lift, fade) = (-170 * part * part, part < 0.35 ? 1 : 1 - (part - 0.35) / 0.65)
            isGone = part >= 1
        case nil: break
        }
        alpha = fade
        transform = CGAffineTransform(translationX: 0, y: 3 * sin(time * 1.9) + lift).rotated(by: face.tilt * .pi / 180).scaledBy(x: 1 / stretch.squareRoot(), y: stretch)
        if isGone { arrive() }
    }

    private func arrive() {
        way = nil
        onGone()
    }

    // MARK: Drawing

    override func draw(_ rect: CGRect) {
        guard let page = UIGraphicsGetCurrentContext() else { return }
        // As in the symbol it comes from
        let scale = bounds.width / 69
        page.scaleBy(x: scale, y: scale)
        page.translateBy(x: -9, y: 77)
        UIColor.tertiaryLabel.set()
        Self.outline.fill()
        page.translateBy(x: face.x, y: face.y)
        for (x, side) in [(32.9, 1.0), (53.9, -1.0)] {
            page.saveGState()
            page.translateBy(x: x, y: -43)
            if mood == .beaming {
                let arc = UIBezierPath()
                arc.move(to: CGPoint(x: -5.5, y: 2.5))
                arc.addQuadCurve(to: CGPoint(x: 5.5, y: 2.5), controlPoint: CGPoint(x: 0, y: -6))
                (arc.lineWidth, arc.lineCapStyle) = (3.4, .round)
                arc.stroke()
            } else {
                page.rotate(by: side * face.slant * .pi / 180)
                let wide = 4.3 * face.wide, high = max(0.5, 6.2 * face.open * lid)
                page.fillEllipse(in: CGRect(x: -wide, y: -high, width: wide * 2, height: high * 2))
            }
            page.restoreGState()
        }
    }

    /// Its edge and what is inside of it: where each begins, and then curves of three points
    private static let outline: UIBezierPath = {
        let path = UIBezierPath()
        path.usesEvenOddFillRule = true
        for line in lines {
            let points = stride(from: 0, to: line.count, by: 2).map { CGPoint(x: line[$0], y: line[$0 + 1]) }
            path.move(to: points[0])
            for index in stride(from: 1, to: points.count, by: 3) { path.addCurve(to: points[index + 2], controlPoint1: points[index], controlPoint2: points[index + 1]) }
            path.close()
        }
        return path
    }()

    private static let lines: [[Double]] = [
        [9, -42.5,
         9, -61.5, 24.4, -76.9, 43.4, -76.9, 62.4, -76.9, 77.8, -61.5, 77.8, -42.5,
         77.8, -31.2, 77.8, -20, 77.8, -8.7, 77.8, -0.6, 71.6, 5.9, 63.9, 5.9,
         59.6, 5.9, 58, -2.1, 53.6, -2.1, 49.3, -2.1, 47.7, 5.9, 43.4, 5.9,
         39.1, 5.9, 37.5, -2.1, 33.1, -2.1, 28.8, -2.1, 27.2, 5.9, 22.9, 5.9,
         15.2, 5.9, 9, -0.6, 9, -8.7, 9, -20, 9, -31.2, 9, -42.5],
        [15.8, -42.5,
         15.8, -31.4, 15.8, -20.3, 15.8, -9.2, 15.8, -5.1, 19, -1.7, 22.9, -1.7,
         27.2, -1.7, 28.8, -9.2, 33.1, -9.2, 37.5, -9.2, 39.1, -1.7, 43.4, -1.7,
         47.7, -1.7, 49.3, -9.2, 53.6, -9.2, 58, -9.2, 59.6, -1.7, 63.9, -1.7,
         67.8, -1.7, 71, -5.1, 71, -9.2, 71, -20.3, 71, -31.4, 71, -42.5,
         71, -57.7, 58.6, -70.1, 43.4, -70.1, 28.2, -70.1, 15.8, -57.7, 15.8, -42.5],
    ]
}

/// What is left of a temporary chat that was closed: its messages drift up and vanish over the new one, which can be used already
final class Farewell: UIView {
    private let ghost = GhostView()
    private var shots: [UIView] = []

    /// Pictures of what was on screen, and where the ghost starts
    init(_ shots: [UIView], ghost place: CGPoint) {
        self.shots = shots
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        for part in shots + [ghost] { addSubview(part) }
        ghost.center = place
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func begin() {
        for (index, shot) in shots.enumerated() {
            UIView.animate(withDuration: 0.75, delay: Double(index) * 0.06, options: .curveEaseIn) {
                shot.transform = CGAffineTransform(translationX: index % 2 == 0 ? -9 : 9, y: -70).scaledBy(x: 0.96, y: 0.96)
                shot.alpha = 0
            }
        }
        ghost.floatsAway { [weak self] in self?.removeFromSuperview() }
        ghost.isAwake = true
    }
}
