import SwiftUI
import ZuChatCore

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.scenePhase) private var phase
    /// Replaced by the real one as soon as iOS tells it
    @State private var screenCorner = 55.0

    var body: some View {
        @Bindable var app = app
        ThemeReader {
            GeometryReader { space in
                let width = min(space.size.width * 0.84, 360)
                SideBySide(width: width, corner: screenCorner) {
                    NavigationStack(path: $app.path) {
                        ChatPage(session: app.session)
                            .id(app.session.id)
                            .navigationDestination(for: Route.self) { Destination(route: $0) }
                    }
                }
            }
            .background { ScreenCornerReader(radius: $screenCorner) }
            .overlay(alignment: .top) { if let toast = app.toast { ToastView(text: toast).padding(.top, 8) } }
        }
        .preferredColorScheme(engine.settings.colorMode.scheme)
        .onChange(of: phase) { if phase == .background { app.left() } }
    }
}

private struct Destination: View {
    let route: Route

    var body: some View {
        switch route {
        case .history: HistoryPage()
        case .search: SearchPage()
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

/// The chat list lies under the main screen, which moves right to show it, by button or by swiping right anywhere on the chat
private struct SideBySide<Main: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let width: Double
    /// The main screen keeps the corners of the iPhone's screen when it moves
    let corner: Double
    @ViewBuilder let main: Main
    @State private var drag = 0.0
    @State private var isDragging = false

    var body: some View {
        // Closed while a page is open, and back when it closes, as on Android
        let isShown = app.isDrawerOpen && app.path.isEmpty
        let progress = min(max((isShown ? 1 : 0) + drag / width, 0), 1)
        ZStack(alignment: .leading) {
            theme.drawer.ignoresSafeArea()
            DrawerView()
                .frame(width: width)
                .ignoresSafeArea(edges: .bottom)
                .offset(x: (progress - 1) * width * 0.25)
                .accessibilityHidden(progress == 0)
                .accessibilityAction(.escape) { set(false) }
            ZStack {
                main.accessibilityHidden(isShown)
                Color.black.opacity((theme.isDark ? 0.18 : 0.04) * progress)
                    .ignoresSafeArea()
                    .onTapGesture { set(false) }
                    .allowsHitTesting(progress > 0)
                    .accessibilityHidden(true)
                edge.opacity(progress > 0 ? 1 : 0)
            }
            .offset(x: progress * width)
        }
        .background { SwipeReader(isActive: app.path.isEmpty, isOpen: isShown, onChange: changed, onEnd: ended) }
        // Without a bounce, as that would show the list on the other side
        .animation(isDragging ? nil : .spring(duration: 0.34, bounce: 0), value: progress)
        .onChange(of: isShown) { if isShown { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
    }

    /// Paints over what is outside the rounded corners. Clipping the screen would also cut the glass off from what is behind it.
    private var edge: some View {
        ZStack {
            OutsideCorners(radius: corner).fill(theme.drawer, style: FillStyle(eoFill: true))
            RoundedRectangle(cornerRadius: corner).strokeBorder(.primary.opacity(theme.isDark ? 0.14 : 0.08), lineWidth: 0.5)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func set(_ open: Bool) { app.isDrawerOpen = open }

    private func changed(_ distance: Double) {
        isDragging = true
        drag = distance
    }

    private func ended(_ distance: Double, _ speed: Double) {
        isDragging = false
        let start = app.isDrawerOpen ? 1.0 : 0
        let end = start + (distance + speed * 0.18) / width
        drag = 0
        let open = end > 0.5
        if open != app.isDrawerOpen { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        set(open)
    }
}

/// A rectangle without the rounded rectangle of the same size inside it
private nonisolated struct OutsideCorners: Shape {
    let radius: Double

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addPath(RoundedRectangle(cornerRadius: radius).path(in: rect))
        return path
    }
}

/// A sideways swipe over the whole window, which leaves scrolling, text and code blocks alone
private struct SwipeReader: UIViewRepresentable {
    let isActive: Bool
    let isOpen: Bool
    let onChange: (Double) -> Void
    let onEnd: (Double, Double) -> Void

    func makeCoordinator() -> Swipe { Swipe() }

    func makeUIView(context: Context) -> UIView {
        let view = Anchor()
        view.swipe = context.coordinator
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let swipe = context.coordinator
        (swipe.isActive, swipe.isOpen, swipe.onChange, swipe.onEnd) = (isActive, isOpen, onChange, onEnd)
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
        var isActive = true, isOpen = false
        var onChange: (Double) -> Void = { _ in }
        var onEnd: (Double, Double) -> Void = { _, _ in }
        lazy var pan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(moved))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            return pan
        }()

        @objc func moved(_ pan: UIPanGestureRecognizer) {
            let distance = pan.translation(in: pan.view).x
            switch pan.state {
            case .changed: onChange(distance)
            case .ended: onEnd(distance, pan.velocity(in: pan.view).x)
            case .cancelled, .failed: onEnd(0, 0)
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard isActive, let window = pan.view as? UIWindow, window.rootViewController?.presentedViewController == nil else { return false }
            let speed = pan.velocity(in: window)
            guard abs(speed.x) > abs(speed.y) * 1.3, isOpen ? speed.x < 0 : speed.x > 0 else { return false }
            // Wide code, tables and rows of chips scroll sideways themselves
            var view = window.hitTest(pan.location(in: window), with: nil)
            while let current = view {
                if let scroll = current as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1,
                   isOpen || scroll.contentOffset.x > -scroll.adjustedContentInset.left + 1 { return false }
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
