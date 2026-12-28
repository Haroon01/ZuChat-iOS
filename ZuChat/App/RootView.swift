import SwiftUI
import ZuChatCore

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.scenePhase) private var phase
    /// Replaced by the real one as soon as iOS tells it
    @State private var screenCorner = 55.0
    @State private var panels = PanelHost()

    var body: some View {
        @Bindable var app = app
        ThemeReader {
            GeometryReader { space in
                // The strip of the chat that stays in view ends just past the battery in the status bar
                let width = space.size.width - 32
                // Pages lie above both the chat and the list, which stay as they are until the page is gone
                NavigationStack(path: $app.path) {
                    SideBySide(width: width, corner: screenCorner) {
                        // No navigation stack of its own: with one in another, iOS cannot find the pages
                        ChatPage(session: app.session).id(app.session.id)
                    }
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    .navigationDestination(for: Route.self) { Destination(route: $0) }
                }
            }
            .background { ScreenCornerReader(radius: $screenCorner) }
            .overlay { PanelLayer(screenCorner: screenCorner) }
            .overlay(alignment: .top) { if let toast = app.toast { ToastView(text: toast).padding(.top, 8) } }
        }
        .environment(panels)
        .preferredColorScheme(engine.settings.colorMode.scheme)
        .autocorrectionDisabled(engine.settings.display.privateKeyboard)
        .onChange(of: phase) { if phase == .background { app.left() } }
    }
}

private struct Destination: View {
    @Environment(Engine.self) private var engine
    let route: Route

    /// The assistant that a page belongs to
    private var owner: ID? {
        switch route {
        case .assistant(let id), .basics(let id), .prompts(let id), .memory(let id), .tools(let id), .memoryFile(let id, _): id
        default: nil
        }
    }

    var body: some View { page.autocorrectionDisabled(engine.settings.usesPrivateKeyboard(for: owner)) }

    @ViewBuilder private var page: some View {
        switch route {
        case .statistics: StatisticsPage()
        case .settings: SettingsPage()
        case .preferences: PreferencesPage()
        case .theme: ThemePage()
        case .notifications: NotificationsPage()
        case .general: GeneralPage()
        case .interface: InterfacePage()
        case .assistants: AssistantsPage()
        case .assistant(let id): AssistantPage(id: id)
        case .basics(let id): AssistantBasicsPage(id: id)
        case .prompts(let id): AssistantPromptsPage(id: id)
        case .memory(let id): AssistantMemoryPage(id: id)
        case .tools(let id): AssistantToolsPage(id: id)
        case .memoryFile(let bank, let path): MemoryFilePage(bank: bank, path: path)
        case .models: ModelsPage()
        case .providers: ProvidersPage()
        case .provider(let id): ProviderPage(id: id)
        case .backup: BackupPage()
        case .files: FilesPage()
        case .about: AboutPage()
        }
    }
}

/// The chat list lies still under the main screen, which moves right to uncover it, by button or by swiping right anywhere on the chat
private struct SideBySide<Main: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(PanelHost.self) private var panels
    @Environment(\.theme) private var theme
    let width: Double
    /// The main screen keeps the corners of the iPhone's screen when it moves
    let corner: Double
    @ViewBuilder let main: Main
    @State private var slide = Slide()

    var body: some View {
        // Nothing here may read the progress, which changes with every frame, or whether the list is open: doing the chat again
        // at the start of a movement would hold it up
        ZStack(alignment: .leading) {
            theme.drawer.ignoresSafeArea()
            DrawerView()
                .frame(width: width)
                .ignoresSafeArea(edges: .bottom)
                .modifier(Speaks(whenOpen: true))
                .accessibilityAction(.escape) { settle(false) }
            ZStack {
                // The message box follows the keyboard by itself
                main.ignoresSafeArea(.keyboard, edges: .bottom).modifier(Speaks(whenOpen: false))
                Shade { settle(false) }.modifier(Shows(slide: slide))
                SheetEdge(corner: corner, slide: slide)
            }
            .modifier(Shift(slide: slide, width: width))
        }
        .background {
            SwipeReader(
                isActive: { [app, panels] in app.path.isEmpty && !panels.isOpen }, isOpen: { [app] in app.isDrawerOpen },
                onStart: started, onChange: { slide.move($0 / width) }, onEnd: ended, onPeek: { app.peek.pull(-$0) }, onPeekEnd: { app.peek.end() }
            )
        }
        .background { Watcher { slide.settle($0) } }
    }

    private func settle(_ open: Bool, speed: Double = 0) {
        slide.settle(open, speed: speed)
        // After the frame in which the movement starts, so that nothing delays it
        Task { app.isDrawerOpen = open }
    }

    private func started() {
        UIApplication.shared.closeKeyboard()
        slide.start()
    }

    private func ended(_ speed: Double) {
        let open = slide.progress + speed * 0.18 / width > 0.5, isNew = open != app.isDrawerOpen
        settle(open, speed: speed / width)
        if isNew { Task { slide.tap() } }
    }
}

private extension UIApplication {
    func closeKeyboard() { sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

/// Follows the buttons that open and close the list
private struct Watcher: View {
    @Environment(AppModel.self) private var app
    let onChange: (Bool) -> Void

    var body: some View {
        Color.clear.onChange(of: app.isDrawerOpen, initial: true) {
            UIApplication.shared.closeKeyboard()
            onChange(app.isDrawerOpen)
        }
    }
}

/// VoiceOver reads only the part that can be used
private struct Speaks: ViewModifier {
    @Environment(AppModel.self) private var app
    let whenOpen: Bool
    func body(content: Content) -> some View { content.accessibilityHidden(app.isDrawerOpen != whenOpen) }
}

/// Lies on the main screen while the list is open; a tap brings the screen back
private struct Shade: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let onTap: () -> Void

    var body: some View {
        Color.black
            .opacity(theme.isDark ? 0.18 : 0.04)
            .ignoresSafeArea()
            .onTapGesture(perform: onTap)
            .allowsHitTesting(app.isDrawerOpen)
            .accessibilityHidden(true)
    }
}

/// Makes the main screen a sheet that lies on the list: round corners, a shadow on the list and light along the edge.
/// It paints over what is outside the corners, as clipping the screen would also cut the glass off from what is behind it.
/// The corners are always there: at rest they lie outside the iPhone's own.
private struct SheetEdge: View {
    @Environment(\.theme) private var theme
    let corner: Double
    let slide: Slide

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner)
        ZStack {
            OutsideCorners(radius: corner).fill(theme.drawer, style: FillStyle(eoFill: true))
            ZStack {
                // Only what falls outside the sheet is wanted
                shape
                    .fill(.black.shadow(.drop(color: .black.opacity(theme.isDark ? 0.7 : 0.22), radius: 26, x: -6)))
                    .mask { OutsideCorners(radius: corner, reach: 90).fill(style: FillStyle(eoFill: true)) }
                shape.strokeBorder(
                    LinearGradient(
                        colors: theme.isDark ? [.white.opacity(0.42), .white.opacity(0.14), .white.opacity(0.26)] : [.black.opacity(0.16), .black.opacity(0.08), .black.opacity(0.14)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 1
                )
                // The edge of a thick sheet catches the light
                shape.inset(by: 1).strokeBorder(.white.opacity(theme.isDark ? 0.08 : 0.9), lineWidth: 1)
            }
            .compositingGroup()
            .modifier(Shows(slide: slide))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// How far the main screen is moved aside, from 0 to 1
@MainActor @Observable private final class Slide {
    private(set) var progress = 0.0
    /// What is on screen now, which differs from the progress during an animation
    @ObservationIgnored var visible = 0.0
    @ObservationIgnored private var origin = 0.0
    @ObservationIgnored private let haptics = UIImpactFeedbackGenerator(style: .soft)
    #if DEBUG
    @ObservationIgnored var samples: [String] = []
    #endif

    func start() {
        haptics.prepare()
        // A moving screen can be caught
        origin = visible
        set(origin)
    }

    func move(_ distance: Double) { set(min(max(origin + distance, 0), 1)) }

    private func set(_ value: Double) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { progress = value }
    }

    func tap() { haptics.impactOccurred() }

    /// Goes on at the speed of the finger, in widths per second
    func settle(_ open: Bool, speed: Double = 0) {
        let end = open ? 1.0 : 0, distance = end - progress
        guard distance != 0 else { return }
        withAnimation(.interpolatingSpring(duration: 0.38, bounce: 0, initialVelocity: min(max(speed / distance, 0), 25))) { progress = end }
        #if DEBUG
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            try? samples.joined(separator: " ").write(toFile: folder + "/slide.txt", atomically: true, encoding: .utf8)
            samples = []
        }
        #endif
    }
}

private struct Shift: ViewModifier {
    let slide: Slide
    let width: Double

    func body(content: Content) -> some View { content.modifier(Moved(slide: slide, progress: slide.progress, width: width)) }

    private struct Moved: ViewModifier, Animatable {
        let slide: Slide
        var progress: Double
        let width: Double
        var animatableData: Double { get { progress } set { progress = newValue } }

        func body(content: Content) -> some View {
            slide.visible = progress
            #if DEBUG
            slide.samples.append("\(Int(CACurrentMediaTime() * 1000)):\(Int(progress * width))")
            #endif
            // Never past the left edge, where the list would show on the other side
            return content.offset(x: width * max(0, progress))
        }
    }
}

private struct Shows: ViewModifier {
    let slide: Slide
    func body(content: Content) -> some View { content.opacity(min(max(slide.progress, 0), 1)) }
}

/// A rectangle without the rounded rectangle of the same size inside it
private nonisolated struct OutsideCorners: Shape {
    let radius: Double
    /// How far it goes on beyond the screen
    var reach = 0.0

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -reach, dy: -reach))
        path.addPath(RoundedRectangle(cornerRadius: radius).path(in: rect))
        return path
    }
}

/// A sideways swipe over the whole window, which leaves scrolling, text and code blocks alone
private struct SwipeReader: UIViewRepresentable {
    let isActive: () -> Bool
    let isOpen: () -> Bool
    let onStart: () -> Void
    let onChange: (Double) -> Void
    let onEnd: (Double) -> Void
    let onPeek: (Double) -> Void
    let onPeekEnd: () -> Void

    func makeCoordinator() -> Swipe { Swipe() }

    func makeUIView(context: Context) -> UIView {
        let view = Anchor()
        view.swipe = context.coordinator
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let swipe = context.coordinator
        (swipe.isActive, swipe.isOpen, swipe.onStart, swipe.onChange, swipe.onEnd) = (isActive, isOpen, onStart, onChange, onEnd)
        (swipe.onPeek, swipe.onPeekEnd) = (onPeek, onPeekEnd)
    }

    static func dismantleUIView(_ view: UIView, coordinator: Swipe) { coordinator.pan.view?.removeGestureRecognizer(coordinator.pan) }

    /// The recogniser sits on the window, so that it sees touches everywhere
    final class Anchor: UIView {
        weak var swipe: Swipe?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window, let swipe { window.addGestureRecognizer(swipe.pan) }
        }
    }

    final class Swipe: NSObject, UIGestureRecognizerDelegate {
        var isActive: () -> Bool = { false }, isOpen: () -> Bool = { false }
        var onChange: (Double) -> Void = { _ in }
        var onStart: () -> Void = {}
        var onPeek: (Double) -> Void = { _ in }
        var onPeekEnd: () -> Void = {}
        /// To the left on the closed chat: shows the times
        private var peeks = false
        var onEnd: (Double) -> Void = { _ in }
        lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            return pan
        }()

        @objc func moved(_ pan: UIPanGestureRecognizer) {
            if peeks {
                switch pan.state {
                case .began: pan.setTranslation(.zero, in: pan.view)
                case .changed: onPeek(pan.translation(in: pan.view).x)
                case .ended, .cancelled, .failed: onPeekEnd()
                default: break
                }
                return
            }
            switch pan.state {
            case .began:
                // Without the way the finger needed to be recognised, which would be a jump
                pan.setTranslation(.zero, in: pan.view)
                onStart()
            case .changed: onChange(pan.translation(in: pan.view).x)
            case .ended: onEnd(pan.velocity(in: pan.view).x)
            case .cancelled, .failed: onEnd(0)
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard isActive(), let window = pan.view as? UIWindow, window.rootViewController?.presentedViewController == nil else { return false }
            let speed = pan.velocity(in: window), isOpen = isOpen()
            guard abs(speed.x) > abs(speed.y) * 1.3, !isOpen || speed.x < 0 else { return false }
            peeks = !isOpen && speed.x < 0
            // Wide code, tables and rows of chips scroll sideways themselves
            var view = window.hitTest(pan.location(in: window), with: nil)
            while let current = view {
                if let scroll = current as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1,
                   isOpen || peeks || scroll.contentOffset.x > -scroll.adjustedContentInset.left + 1 { return false }
                if current is UISlider || (current is UITextView && current.isFirstResponder) { return false }
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
