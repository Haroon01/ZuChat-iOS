import SwiftUI
import ZuChatCore

/// The chat with its list, and the pages above it.
///
/// A page brings its own navigation stack with it. The stack's bar slides in and out together with the page, and within a stack
/// every page has a bar, so that iOS never has to make one appear or go in the middle of a swipe.
struct Pages<Home: View, Page: View>: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    /// The page that is open, or the one below it
    let first: Route?
    let corner: Double
    @ViewBuilder let home: Home
    @ViewBuilder let page: (Route) -> Page

    func makeUIViewController(context: Context) -> PageController {
        let base = UIHostingController(rootView: Hosted { home }.environment(app).environment(engine))
        // The keyboard is left to the views
        base.safeAreaRegions = .container
        let controller = PageController(rootViewController: base)
        controller.depth = { [app] in app.path.count }
        controller.onReturn = { [app] in if !app.path.isEmpty { app.path = [] } }
        return controller
    }

    func updateUIViewController(_ controller: PageController, context: Context) {
        controller.corner = corner
        controller.viewControllers.dropFirst().forEach { $0.view.backgroundColor = UIColor(theme.page) }
        controller.show(first) { route in
            let host = UIHostingController(rootView: Hosted { PageStack(first: route, page: page) }.environment(app).environment(engine))
            host.view.backgroundColor = UIColor(theme.page)
            return host
        }
    }
}

/// What everything needs that starts a new tree of views
struct Hosted<Content: View>: View {
    @Environment(Engine.self) private var engine
    @ViewBuilder let content: Content
    var body: some View { ThemeReader { content }.autocorrectionDisabled(engine.settings.display.privateKeyboard) }
}

/// A page that was opened from the chat or its list, and those that follow it
private struct PageStack<Page: View>: View {
    @Environment(AppModel.self) private var app
    let first: Route
    let page: (Route) -> Page

    var body: some View {
        NavigationStack(path: Binding { Array(app.path.dropFirst()) } set: { if !app.path.isEmpty { app.path = [first] + $0 } }) {
            page(first)
                .toolbar {
                    // The stack does not know that there is something below its first page
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.backward") { app.path = [] }.accessibilityIdentifier("BackButton")
                    }
                }
                .navigationDestination(for: Route.self) { page($0) }
        }
    }
}

final class PageController: UINavigationController, UINavigationControllerDelegate, UIGestureRecognizerDelegate {
    var depth: () -> Int = { 0 }
    var onReturn: () -> Void = {}
    /// Of the screen
    var corner = 0.0
    private var route: Route?
    /// The page under a finger
    private var pull: PagePull?

    /// Takes the page away from anywhere on it. The gesture of iOS for that does not come along without a bar.
    private lazy var pan: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        pan.startsAfter(5)
        return pan
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        super.setNavigationBarHidden(true, animated: false)
        delegate = self
        interactivePopGestureRecognizer?.delegate = self
        interactiveContentPopGestureRecognizer?.delegate = self
        view.addGestureRecognizer(pan)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The stacks of the pages, whose own swipes start as soon
        var open = children
        while let next = open.popLast() {
            if let stack = next as? UINavigationController { stack.interactiveContentPopGestureRecognizer?.startsAfter(5) }
            open += next.children
        }
    }

    /// The pages have bars; this one stays away, whatever they ask for
    override func setNavigationBarHidden(_ hidden: Bool, animated: Bool) { super.setNavigationBarHidden(true, animated: false) }

    func show(_ new: Route?, make: (Route) -> UIViewController) {
        guard new != route else { return }
        route = new
        if let new {
            if viewControllers.count > 1 { setViewControllers([viewControllers[0], make(new)], animated: false) } else { pushViewController(make(new), animated: true) }
        } else if viewControllers.count > 1 { popToRootViewController(animated: true) }
    }

    /// After a swipe too, but not one that was given up
    func navigationController(_ controller: UINavigationController, didShow shown: UIViewController, animated: Bool) {
        guard viewControllers.count == 1, route != nil else { return }
        route = nil
        onReturn()
    }

    // MARK: Swiping back

    func navigationController(_ controller: UINavigationController, animationControllerFor operation: UINavigationController.Operation, from: UIViewController, to: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        operation == .pop ? pull : nil
    }

    func navigationController(_ controller: UINavigationController, interactionControllerFor animation: any UIViewControllerAnimatedTransitioning) -> (any UIViewControllerInteractiveTransitioning)? { pull }

    @objc private func moved(_ pan: UIPanGestureRecognizer) {
        let way = pan.translation(in: view).x, speed = pan.velocity(in: view).x
        switch pan.state {
        case .began:
            Smooth.begins(.page)
            pan.setTranslation(.zero, in: view)
            pull = PagePull(corner: corner) { [weak self] in self?.pull = nil }
            popViewController(animated: true)
        case .changed: pull?.move(way)
        case .ended:
            Smooth.runs(.page, for: 0.8)
            pull?.settle(goes: way + speed * 0.18 > view.bounds.width / 2, speed: speed)
        case .cancelled, .failed:
            Smooth.runs(.page, for: 0.8)
            pull?.settle(goes: false, speed: 0)
        default: break
        }
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        // Never on the chat, where there is nothing to go back to: that would lock the app. Deeper pages belong to their own stack.
        guard recognizer === pan, viewControllers.count > 1, depth() == 1, transitionCoordinator == nil, presentedViewController == nil else { return false }
        let speed = pan.velocity(in: view)
        guard speed.x > abs(speed.y) * 0.8 else { return false }
        // What moves sideways itself goes first
        var current = view.hitTest(pan.location(in: view), with: nil)
        while let next = current {
            if next is UISlider || next is UISwitch || (next as? UITextView)?.isFirstResponder == true { return false }
            if let scroll = next as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1, scroll.contentOffset.x > -scroll.adjustedContentInset.left + 1 { return false }
            current = next.superview
        }
        return true
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer === pan && other is UIPanGestureRecognizer && other.view is UIScrollView
    }
}

/// Moves a page to the right with the finger, and what is below it a third as far
private final class PagePull: NSObject, UIViewControllerAnimatedTransitioning, UIViewControllerInteractiveTransitioning {
    private let corner: Double
    private var context: (any UIViewControllerContextTransitioning)?
    private var page: UIView?
    private var below: UIView?
    private let shade = UIView()
    private var way = 0.0
    /// The finger was gone before iOS was ready
    private var end: (goes: Bool, speed: Double)?

    private let onEnd: () -> Void
    #if DEBUG
    private let meter = WorkMeter()
    #endif

    init(corner: Double, onEnd: @escaping () -> Void) { (self.corner, self.onEnd) = (corner, onEnd) }

    func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0.35 }
    func animateTransition(using context: any UIViewControllerContextTransitioning) { startInteractiveTransition(context) }

    func startInteractiveTransition(_ context: any UIViewControllerContextTransitioning) {
        guard let page = context.view(forKey: .from), let below = context.view(forKey: .to), let next = context.viewController(forKey: .to) else {
            context.finishInteractiveTransition()
            context.completeTransition(true)
            return onEnd()
        }
        (self.context, self.page, self.below) = (context, page, below)
        below.frame = context.finalFrame(for: next)
        context.containerView.insertSubview(below, belowSubview: page)
        shade.frame = below.bounds
        shade.backgroundColor = .black
        below.addSubview(shade)
        // Only the side that comes into view is round: what lies below would show through the corners on the other one
        page.layer.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        page.layer.cornerCurve = .continuous
        page.clipsToBounds = true
        // Until the page is at rest again, so that nobody sees them change
        page.layer.cornerRadius = corner
        place(way)
        #if DEBUG
        meter.start()
        #endif
        if let end { settle(goes: end.goes, speed: end.speed) }
    }

    func move(_ way: Double) {
        self.way = max(0, way)
        guard let context, let page else { return }
        place(self.way, slides: true)
        context.updateInteractiveTransition(min(self.way / max(page.bounds.width, 1), 1))
    }

    /// Under a finger both only slide, see `slide`
    private func place(_ way: Double, slides: Bool = false) {
        guard let page, let below else { return }
        let progress = min(way / max(page.bounds.width, 1), 1), back = -(1 - progress) * page.bounds.width * 0.3
        if slides {
            page.slide(way)
            below.slide(back)
        } else {
            page.transform = CGAffineTransform(translationX: way, y: 0)
            below.transform = CGAffineTransform(translationX: back, y: 0)
        }
        shade.alpha = (1 - progress) * 0.12
    }

    /// Goes on at the speed of the finger
    func settle(goes: Bool, speed: Double) {
        guard let context, let page, let below else { return end = (goes, speed) }
        #if DEBUG
        meter.stop("page.txt")
        #endif
        let target = goes ? Double(page.bounds.width) : 0, left = target - way
        let animator = UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters.arriving(speed: abs(left) > 1 ? speed / left : 0))
        animator.addAnimations { self.place(target) }
        animator.addCompletion { _ in
            page.transform = .identity
            below.transform = .identity
            page.layer.cornerRadius = 0
            page.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            page.clipsToBounds = false
            self.shade.removeFromSuperview()
            context.completeTransition(goes)
            self.onEnd()
        }
        if goes { context.finishInteractiveTransition() } else { context.cancelInteractiveTransition() }
        animator.startAnimation()
    }
}

extension UIGestureRecognizer {
    /// How far a finger has to move before a swipe starts, 10 points on iOS. A quick flick is shorter than that and would tap what is
    /// under it. iOS has no public setting for it, so nothing happens where this one is missing.
    func startsAfter(_ way: Double) {
        let name = NSSelectorFromString("_setHysteresis:")
        guard responds(to: name), let method = method(for: name) else { return }
        typealias Setter = @convention(c) (NSObject, Selector, CGFloat) -> Void
        unsafeBitCast(method, to: Setter.self)(self, name, way)
    }
}
