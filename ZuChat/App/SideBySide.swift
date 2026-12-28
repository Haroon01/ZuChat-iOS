import SwiftUI

/// The chat list lies still under the main screen, a sheet with round corners that moves right to uncover it.
///
/// UIKit moves the sheet, as one layer: SwiftUI would do the whole chat again for every frame. The layer also cuts the corners off
/// for real, so that the list shows through them.
struct SideBySide<List: View, Main: View>: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(PanelHost.self) private var panels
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
        ThemeReader { content }.environment(app).environment(engine).environment(panels)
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
    private let edge = UIView()
    private let light = CAGradientLayer()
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
        edge.layer.addSublayer(light)
        light.mask = line
        line.fillColor = nil
        line.strokeColor = UIColor.black.cgColor
        line.lineWidth = 1
        carrier.layer.shadowColor = UIColor.black.cgColor
        carrier.layer.shadowOffset = CGSize(width: -5, height: 0)
        carrier.layer.shadowRadius = 22
        place(0)
    }

    // The gestures of iOS that go back a page jam everything when they start here, where there is no page to go back to

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        allowGoingBack(false)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        allowGoingBack(true)
    }

    private func allowGoingBack(_ isAllowed: Bool) {
        navigationController?.interactivePopGestureRecognizer?.isEnabled = isAllowed
        navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = isAllowed
    }

    func look(width: Double, corner: Double, theme: Theme) {
        loadViewIfNeeded()
        view.backgroundColor = UIColor(theme.drawer)
        sheet.backgroundColor = UIColor(theme.background)
        carrier.layer.shadowOpacity = theme.isDark ? 0.38 : 0.13
        let tones: [UIColor] = theme.isDark
            ? [.white.withAlphaComponent(0.22), .white.withAlphaComponent(0.08), .white.withAlphaComponent(0.15)]
            : [.black.withAlphaComponent(0.08), .black.withAlphaComponent(0.04), .black.withAlphaComponent(0.07)]
        light.colors = tones.map(\.cgColor)
        guard width != self.width || corner != self.corner || theme.isDark != isDark else { return }
        (self.width, self.corner, isDark) = (width, corner, theme.isDark)
        view.setNeedsLayout()
        place(progress)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        list.view.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        // The frame of a moved view must not be set
        carrier.bounds = CGRect(origin: .zero, size: bounds.size)
        carrier.center = CGPoint(x: bounds.midX, y: bounds.midY)
        for part in [sheet, main.view!, shade, edge] where part.frame != carrier.bounds { part.frame = carrier.bounds }
        sheet.layer.cornerRadius = corner
        carrier.layer.shadowPath = UIBezierPath(roundedRect: carrier.bounds, cornerRadius: corner).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        light.frame = carrier.bounds
        line.frame = carrier.bounds
        line.path = UIBezierPath(roundedRect: carrier.bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: corner - 0.5).cgPath
        CATransaction.commit()
    }

    func place(_ progress: Double) {
        self.progress = progress
        carrier.transform = CGAffineTransform(translationX: width * progress, y: 0)
        shade.alpha = progress * (isDark ? 0.09 : 0.03)
        edge.alpha = min(1, progress * 4)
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
        sheet?.place(now)
        #if DEBUG
        record()
        #endif
    }

    func move(_ distance: Double) { sheet?.place(min(max(origin + distance, 0), 1)) }

    func tap() { haptics.impactOccurred() }

    /// Goes on at the speed of the finger, in widths per second
    func settle(_ open: Bool, speed: Double = 0) {
        guard let sheet else { return }
        sheet.use(list: open)
        let end = open ? 1.0 : 0
        guard end != sheet.progress else { return }
        let now = sheet.visible, distance = end - now
        stop()
        sheet.place(now)
        let spring = UISpringTimingParameters(
            mass: 1, stiffness: 270, damping: 2 * 270.0.squareRoot(),
            initialVelocity: CGVector(dx: abs(distance) > 0.001 ? min(max(speed / distance, 0), 25) : 0, dy: 0)
        )
        let animator = UIViewPropertyAnimator(duration: 0, timingParameters: spring)
        animator.isInterruptible = true
        animator.addAnimations { sheet.place(end) }
        animator.startAnimation()
        self.animator = animator
        #if DEBUG
        record()
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            write()
        }
        #endif
    }

    private func stop() {
        if let animator, animator.state == .active { animator.stopAnimation(true) }
        animator = nil
    }

    #if DEBUG
    /// For the tests: where the sheet was in each frame
    private var samples: [String] = []
    private var link: CADisplayLink?

    private func record() {
        guard link == nil, ProcessInfo.processInfo.environment["ZUCHAT_OUT"] != nil else { return }
        link = CADisplayLink(target: self, selector: #selector(sample))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func sample() {
        guard let sheet else { return }
        samples.append("\(Int(CACurrentMediaTime() * 1000)):\(Int(sheet.visible * sheet.width))")
    }

    private func write() {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"], link != nil else { return }
        link?.invalidate()
        link = nil
        try? samples.joined(separator: " ").write(toFile: folder + "/slide.txt", atomically: true, encoding: .utf8)
        samples = []
    }
    #endif
}
