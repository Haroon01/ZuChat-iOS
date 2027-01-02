import SwiftUI
import ZuChatCore

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.scenePhase) private var phase
    /// Replaced by the real one as soon as iOS tells it
    @State private var screenCorner = 55.0

    var body: some View {
        ThemeReader {
            GeometryReader { space in
                // The strip of the chat that stays in view ends just past the battery in the status bar
                let width = space.size.width - 32
                if app.isWelcoming {
                    WelcomeView().transition(.opacity)
                } else {
                    // Pages lie above both the chat and the list, which stay as they are until the page is gone
                    Pages(first: app.path.first, corner: screenCorner) { Home(width: width, corner: screenCorner) } page: { Destination(route: $0) }.ignoresSafeArea()
                }
            }
            .background { ScreenCornerReader(radius: $screenCorner) }
            .alert(app.problem ?? "", isPresented: Binding { app.problem != nil } set: { if !$0 { app.problem = nil } }) { Button("OK") {} }
        }
        #if DEBUG
        .preferredColorScheme(Demo.scheme)
        #endif
        .autocorrectionDisabled(engine.settings.display.privateKeyboard)
        .onChange(of: app.curtain, initial: true) { app.drawCurtain() }
        .onChange(of: phase, initial: true) {
            if phase == .active { app.cameBack() }
            app.phase = phase
            if phase == .background { app.left() }
            // Once a day. Without a connection the last list stays, and the sheet with the models says so if there is none yet.
            if phase == .active {
                Task { try? await engine.checkModels() }
                Task { await app.credit.update() }
                app.backups.check()
            }
        }
    }
}

private struct Destination: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let route: Route

    var body: some View {
        Group {
            // Nothing until it is open. One that was open stays as it is, under the curtain.
            if let id = route.owner, app.lock.isLocked(id), !app.lock.expired.contains(id) { LockedPage() } else { page }
        }
        .autocorrectionDisabled(engine.settings.usesPrivateKeyboard(for: route.owner))
    }

    @ViewBuilder private var page: some View {
        switch route {
        case .statistics: StatisticsPage()
        case .settings: SettingsPage()
        case .openRouter: OpenRouterPage()
        case .models: ModelsPage()
        case .titlePrompt: TitlePromptPage()
        case .memoryPrompt: MemoryPromptPage()
        case .assistants: AssistantsPage()
        case .assistant(let id): AssistantPage(id: id)
        case .instructions(let id): InstructionsPage(id: id)
        case .memory(let id): AssistantMemoryPage(id: id)
        case .tools(let id): AssistantToolsPage(id: id)
        case .advanced(let id): AdvancedPage(id: id)
        case .memoryFile(let bank, let path): MemoryFilePage(bank: bank, path: path)
        case .appearance: AppearancePage()
        case .codeBlocks: CodeBlocksPage()
        case .chats: ChatsPage()
        case .backup: BackupPage()
        case .autoBackup: AutoBackupPage()
        case .storage: StoragePage()
        case .files: FilesPage()
        case .about: AboutPage()
        }
    }
}

/// Below the curtain, which comes at once
private struct LockedPage: View {
    @Environment(\.theme) private var theme
    var body: some View { theme.page.ignoresSafeArea().navigationTitle("").navigationBarTitleDisplayMode(.inline) }
}

/// The chat with its list, and what moves them: a button, or a swipe to the right anywhere on the chat
private struct Home: View {
    @Environment(AppModel.self) private var app
    let width: Double
    /// Told by iOS only after the first frame, so it is asked for here again
    @State var corner: Double
    @State private var slide = Slide()

    var body: some View {
        SideBySide(slide: slide, width: width, corner: corner, onTap: { settle(false) }) {
            DrawerView().ignoresSafeArea(edges: .bottom).accessibilityAction(.escape) { settle(false) }
        } main: {
            OpenChat()
        }
        .ignoresSafeArea()
        .background { ScreenCornerReader(radius: $corner) }
        .background {
            SwipeReader(
                isActive: { [app] in app.path.isEmpty }, isOpen: { [app] in app.isDrawerOpen },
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
        app.isSliding = true
    }

    private func ended(_ speed: Double) {
        app.isSliding = false
        #if DEBUG
        // Stays where the finger left it, for a picture
        if CommandLine.arguments.contains("--held") { return }
        #endif
        // A quarter of the way is enough to close the list: a short or slow swipe sprang back, as if it had not been noticed
        let open = slide.progress + speed * 0.18 / width > (app.isDrawerOpen ? 0.75 : 0.5), isNew = open != app.isDrawerOpen
        settle(open, speed: speed / width)
        if isNew { Task { slide.tap() } }
    }
}

/// Asks for the chat itself, so that another one does not touch anything else
private struct OpenChat: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        // Its own stack, for a real bar. Nothing is ever pushed here.
        NavigationStack { ChatPage(session: app.session).id(app.session.id).ignoresSafeArea(.keyboard, edges: .bottom) }
            .onChange(of: app.session.id) { WebSheet.close() }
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
            pan.startsAfter(6)
            return pan
        }()

        @objc func moved(_ pan: UIPanGestureRecognizer) {
            #if DEBUG
            if pan.state == .ended || pan.state == .cancelled { note("own \(pan.state.rawValue), peeks \(peeks), way \(pan.translation(in: pan.view)), speed \(pan.velocity(in: pan.view))") }
            #endif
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

        /// The buttons beside a chat that was swiped aside. iOS keeps them in a view of their own.
        private static func showsActions(_ view: UIView, _ depth: Int) -> Bool {
            view.subviews.contains { part in
                !part.isHidden && (String(describing: type(of: part)).contains("SwipeAction") && part.bounds.width > 8 || depth < 3 && showsActions(part, depth + 1))
            }
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            let reason = refusal()
            #if DEBUG
            note("\(reason ?? "begins") \(pan.velocity(in: pan.view))")
            #endif
            return reason == nil
        }

        /// Why a swipe is left to something else, or nothing
        private func refusal() -> String? {
            guard isActive(), let window = pan.view as? UIWindow else { return "page" }
            guard window.rootViewController?.presentedViewController == nil else { return "presented" }
            let speed = pan.velocity(in: window), isOpen = isOpen()
            guard abs(speed.x) > abs(speed.y) * (isOpen ? 0.8 : 1.1), !isOpen || speed.x < 0 else { return "direction" }
            peeks = !isOpen && speed.x < 0
            // Wide code, tables and rows of chips scroll sideways themselves
            var view = window.hitTest(pan.location(in: window), with: nil)
            while let current = view {
                // A chat that was swiped aside goes back first
                if isOpen, let row = current as? UICollectionViewCell, max(row.frame.minX, row.contentView.frame.minX) > 8 { return "row aside" }
                if isOpen, let list = current as? UICollectionView, Self.showsActions(list, 0) { return "actions" }
                if let scroll = current as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1,
                   isOpen || peeks || scroll.contentOffset.x > -scroll.adjustedContentInset.left + 1 { return "wide \(type(of: scroll))" }
                if current is UISlider || (current is UITextView && current.isFirstResponder) { return "text" }
                view = current.superview
            }
            return nil
        }

        #if DEBUG
        /// For the tests: what became of each swipe
        func note(_ text: String) {
            guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
            let path = folder + "/swipe.txt", old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            try? (old + "\(Int(CACurrentMediaTime() * 1000)) open \(isOpen()): \(text)\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        #endif

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
