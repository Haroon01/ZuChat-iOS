import SwiftUI
import ZuChatCore

/// The chat with its list, and the pages above it.
///
/// A page brings its own navigation stack with it. The stack's bar slides in and out together with the page, and within a stack
/// every page has a bar, so that iOS never has to make one appear or go in the middle of a swipe.
struct Pages<Home: View, Page: View>: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    /// The page that is open, or the one below it
    let first: Route?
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
        controller.show(first) { route in
            let host = UIHostingController(rootView: Hosted { PageStack(first: route, page: page) }.environment(app).environment(engine))
            host.view.backgroundColor = .systemGroupedBackground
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
    private var route: Route?

    override func viewDidLoad() {
        super.viewDidLoad()
        super.setNavigationBarHidden(true, animated: false)
        delegate = self
        // Without a bar iOS turns its gestures for going back off
        interactivePopGestureRecognizer?.delegate = self
        interactiveContentPopGestureRecognizer?.delegate = self
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The stacks of the pages too
        var open: [UIViewController] = [self]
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

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        // Never on the chat, where there is nothing to go back to: that would lock the app. Deeper pages belong to their own stack.
        guard viewControllers.count > 1, depth() == 1, transitionCoordinator == nil, presentedViewController == nil else { return false }
        guard recognizer !== interactivePopGestureRecognizer, let pan = recognizer as? UIPanGestureRecognizer else { return true }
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
        other is UIPanGestureRecognizer && other.view is UIScrollView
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
