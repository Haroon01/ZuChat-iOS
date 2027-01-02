import SwiftUI
import ZuChatCore

/// The chat list lies still under the main screen, a sheet with round corners that moves right to uncover it.
///
/// UIKit moves the sheet, as one layer: SwiftUI would do the whole chat again for every frame. The layer also cuts the corners off
/// for real, so that the list shows through them.
struct SideBySide<List: View, Main: View>: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let slide: Slide
    let width: Double
    /// The main screen keeps the corners of the iPhone's screen when it moves
    let corner: Double
    let onTap: () -> Void
    @ViewBuilder let list: List
    @ViewBuilder let main: Main

    func makeUIViewController(context: Context) -> SheetController {
        let controller = SheetController()
        slide.sheet = controller
        // Set once. Both follow the models by themselves, and get only what they need: the whole environment of another
        // host would also hand them its focus and touches.
        controller.list.rootView = AnyView(part(list))
        controller.main.rootView = AnyView(part(main))
        return controller
    }

    private func part(_ content: some View) -> some View {
        Hosted { content }.environment(app).environment(engine)
    }

    func updateUIViewController(_ controller: SheetController, context: Context) {
        controller.onTap = onTap
        controller.look(width: width, corner: corner, theme: theme)
    }
}

final class SheetController: UIViewController {
    let list = UIHostingController(rootView: AnyView(EmptyView()))
    let main = UIHostingController(rootView: AnyView(EmptyView()))
    var onTap: () -> Void = {}
    private(set) var width = 370.0
    private var corner = 0.0
    private var isDark = false
    private(set) var progress = 0.0

    /// Moves, and throws the shadow
    let carrier = UIView()
    /// Cuts the corners off
    private let sheet = UIView()
    private let shade = UIView()
    /// Under a finger, or on its way without one
    var isMoving = false { didSet { round() } }
    /// The main screen gets out of focus as it leaves
    private let blur = BlurView()
    private let clock = FrameClock("focus")
    private let edge = UIView()
    private let line = CAShapeLayer()

    override func viewDidLoad() {
        super.viewDidLoad()
        for host in [list, main] {
            // The keyboard is left to the views
            host.safeAreaRegions = .container
            host.view.backgroundColor = .clear
            addChild(host)
        }
        view.addSubview(list.view)
        view.addSubview(carrier)
        carrier.addSubview(sheet)
        sheet.addSubview(main.view)
        sheet.addSubview(blur)
        sheet.addSubview(shade)
        carrier.addSubview(edge)
        list.didMove(toParent: self)
        main.didMove(toParent: self)

        sheet.clipsToBounds = true
        sheet.layer.cornerCurve = .continuous
        shade.backgroundColor = .black
        shade.isUserInteractionEnabled = false
        shade.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        edge.isUserInteractionEnabled = false
        edge.layer.addSublayer(line)
        line.fillColor = nil
        // iOS ends whatever is on its way when the app is left, and light and dark each have a blur of their own
        NotificationCenter.default.addObserver(self, selector: #selector(focusAgain), name: UIApplication.willEnterForegroundNotification, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: Self, _) in controller.focusAgain() }
        line.lineWidth = 1
        carrier.layer.shadowColor = UIColor.black.cgColor
        carrier.layer.shadowOffset = CGSize(width: -5, height: 0)
        carrier.layer.shadowRadius = 22
        place(0)
    }

    func look(width: Double, corner: Double, theme: Theme) {
        loadViewIfNeeded()
        view.backgroundColor = UIColor(theme.drawer)
        sheet.backgroundColor = UIColor(theme.background)
        carrier.layer.shadowOpacity = theme.isDark ? 0.42 : 0.143
        // The same all the way round, and hardly to be seen: the shadow makes the sheet
        line.strokeColor = (theme.isDark ? UIColor.white.withAlphaComponent(0.1) : .black.withAlphaComponent(0.05)).cgColor
        guard width != self.width || corner != self.corner || theme.isDark != isDark else { return }
        (self.width, self.corner, isDark) = (width, corner, theme.isDark)
        view.setNeedsLayout()
        place(progress)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isShown = true
        guard progress > 0, !isMoving else { return focusAgain() }
        // The strip beside the list goes out of focus again, which would be a jolt at once
        let goal = Self.blur(at: progress)
        blur.strength = 0
        beginFocus()
        var time = 0.0
        clock.start { [weak self] seconds in
            guard let self else { return }
            time += seconds
            blur.strength = goal * min(time / 0.25, 1)
            guard time >= 0.25 else { return }
            clock.stop()
            restFocus()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isShown = false
    }

    /// Under a page, and while that comes or goes, nothing of the blur lasts
    private var isShown = false

    /// Back on screen: the blur as it was, and at rest again
    @objc private func focusAgain() {
        // One that is moving ends with this by itself
        guard isShown, !isMoving else { return }
        clock.stop()
        beginFocus()
        focus(progress)
        restFocus()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        list.view.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        // The frame of a moved view must not be set
        carrier.bounds = CGRect(origin: .zero, size: bounds.size)
        carrier.center = CGPoint(x: bounds.midX, y: bounds.midY)
        for part in [sheet, main.view!, blur, shade, edge] where part.frame != carrier.bounds { part.frame = carrier.bounds }
        round()
        carrier.layer.shadowPath = UIBezierPath(roundedRect: carrier.bounds, cornerRadius: corner).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.frame = carrier.bounds
        line.path = UIBezierPath(roundedRect: carrier.bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: corner - 0.5).cgPath
        CATransaction.commit()
    }

    /// The corners of the screen, for as long as the sheet is held, moving or aside. Only at rest over the whole screen it is square and leaves
    /// them to the screen itself: the two curves never match to the last pixel, and what lies below showed through.
    private func round() {
        let new = isMoving || progress > 0 ? corner : 0
        guard sheet.layer.cornerRadius != new else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheet.layer.cornerRadius = new
        CATransaction.commit()
    }

    func place(_ progress: Double) {
        self.progress = progress
        carrier.transform = CGAffineTransform(translationX: width * progress, y: 0)
        shade.alpha = progress * (isDark ? 0.099 : 0.033)
        edge.alpha = min(1, progress * 4)
    }

    // An experiment: three ways to follow a finger
    private static let way = ["--layer", "--scrub"].first { CommandLine.arguments.contains($0) } ?? ""
    private var puller: UIViewPropertyAnimator?

    func beginPull(_ now: Double) {
        guard Self.way == "--scrub" else { return place(now) }
        place(0)
        let puller = UIViewPropertyAnimator(duration: 1, curve: .linear) { [self] in place(1) }
        puller.scrubsLinearly = true
        puller.pausesOnCompletion = true
        puller.pauseAnimation()
        puller.fractionComplete = now
        self.puller = puller
        progress = now
    }

    func pull(_ now: Double) {
        switch Self.way {
        case "--scrub":
            progress = now
            puller?.fractionComplete = now
        case "--layer":
            progress = now
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            carrier.layer.setAffineTransform(CGAffineTransform(translationX: width * now, y: 0))
            shade.layer.opacity = Float(now * (isDark ? 0.099 : 0.033))
            edge.layer.opacity = Float(min(1, now * 4))
            CATransaction.commit()
        default: place(now)
        }
    }

    func endPull() {
        guard let puller else { return }
        self.puller = nil
        let now = progress
        puller.stopAnimation(true)
        place(now)
    }

    /// Under a finger. iOS cannot move a blur by itself, so it follows the sheet from frame to frame while that is on its way.
    /// Only once the sheet is nearly gone, so that nobody sees it as a whole out of focus: just the strip that stays beside the list.
    func focus(_ progress: Double) { blur.strength = Self.blur(at: progress) }

    private static func blur(at progress: Double) -> Double {
        let part = min(max((progress - 0.74) / 0.24, 0), 1)
        return part * part * (3 - 2 * part) * 0.12
    }

    #if DEBUG
    var radius: Double { sheet.layer.cornerRadius }
    #endif
    func restFocus() { blur.rest() }
    /// Before every movement
    func beginFocus() { blur.begin() }

    func followFocus(_ on: Bool) {
        guard on else { return clock.stop() }
        clock.start { [weak self] _ in
            guard let self else { return }
            let now = min(max(visible, 0), 1)
            focus(now)
        }
    }

    /// Where the sheet is on screen now
    var visible: Double { width > 0 ? ((carrier.layer.presentation() ?? carrier.layer).affineTransform().tx) / width : 0 }

    /// Which part can be used, by touch and by VoiceOver
    func use(list isOpen: Bool) {
        shade.isUserInteractionEnabled = isOpen
        list.view.accessibilityElementsHidden = !isOpen
        main.view.accessibilityElementsHidden = isOpen
    }

    @objc private func tapped() { onTap() }
}

extension UISpringTimingParameters {
    /// Goes on at the speed of the finger, in ways per second, and stops exactly at the end. A faster flick gets a stiffer spring:
    /// one that is faster than its spring would shoot past the end and come back.
    static func arriving(speed: Double) -> UISpringTimingParameters {
        let speed = min(max(speed, 0), 45), pace = max(speed, 21)
        return UISpringTimingParameters(mass: 1, stiffness: pace * pace, damping: 2 * pace, initialVelocity: CGVector(dx: speed, dy: 0))
    }
}

/// Moves the main screen aside, from 0 to 1
@MainActor final class Slide {
    weak var sheet: SheetController?
    var progress: Double { sheet?.progress ?? 0 }
    private var origin = 0.0
    private var animator: UIViewPropertyAnimator?
    private let haptics = UIImpactFeedbackGenerator(style: .soft)

    func start() {
        haptics.prepare()
        // A moving screen can be caught
        let now = sheet?.visible ?? 0
        stop()
        origin = now
        Smooth.begins(.sidebar)
        sheet?.beginFocus()
        sheet?.isMoving = true
        sheet?.beginPull(now)
        sheet?.focus(now)
        #if DEBUG
        record()
        meter.start()
        #endif
    }

    func move(_ distance: Double) {
        let new = min(max(origin + distance, 0), 1)
        sheet?.pull(new)
        sheet?.focus(new)
    }

    func tap() { haptics.impactOccurred() }

    /// Goes on at the speed of the finger, in widths per second
    func settle(_ open: Bool, speed: Double = 0) {
        guard let sheet else { return }
        sheet.endPull()
        sheet.use(list: open)
        let end = open ? 1.0 : 0
        guard end != sheet.progress else {
            // Let go exactly at its end. It can also be on the way there still.
            if animator?.state != .active {
                sheet.isMoving = false
                Smooth.rests(.sidebar)
            }
            return
        }
        let now = sheet.visible, distance = end - now
        stop()
        Smooth.begins(.sidebar)
        if !sheet.isMoving { sheet.beginFocus() }
        #if DEBUG
        meter.stop("finger.txt")
        meter.start()
        #endif
        sheet.isMoving = true
        sheet.place(now)
        let animator = UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters.arriving(speed: abs(distance) > 0.001 ? speed / distance : 0))
        animator.isInterruptible = true
        animator.addAnimations { sheet.place(end) }
        animator.addCompletion { [weak self] _ in
            guard let self, self.animator === animator else { return }
            sheet.followFocus(false)
            sheet.focus(end)
            sheet.restFocus()
            sheet.isMoving = false
            Smooth.rests(.sidebar)
        }
        animator.startAnimation()
        self.animator = animator
        sheet.followFocus(true)
        #if DEBUG
        record()
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            write()
            meter.stop("settle.txt")
        }
        #endif
    }

    private func stop() {
        if let animator, animator.state == .active { animator.stopAnimation(true) }
        animator = nil
        sheet?.followFocus(false)
    }

    #if DEBUG
    /// For the tests: where the sheet was in each frame
    private var samples: [String] = []
    /// And its corner radius there
    private var corners: [String] = []
    private var link: CADisplayLink?
    private let meter = WorkMeter()

    private func record() {
        guard link == nil, ProcessInfo.processInfo.environment["ZUCHAT_OUT"] != nil else { return }
        link = CADisplayLink(target: self, selector: #selector(sample))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func sample() {
        guard let sheet else { return }
        samples.append("\(Int(CACurrentMediaTime() * 1000)):\(Int(sheet.visible * sheet.width))")
        corners.append("\(Int(sheet.visible * sheet.width)):\(Int(sheet.radius))")
    }

    private func write() {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"], link != nil else { return }
        link?.invalidate()
        link = nil
        try? samples.joined(separator: " ").write(toFile: folder + "/slide.txt", atomically: true, encoding: .utf8)
        try? corners.joined(separator: " ").write(toFile: folder + "/corners.txt", atomically: true, encoding: .utf8)
        (samples, corners) = ([], [])
    }
    #endif
}
