import SwiftUI
import ZuChatCore

extension EnvironmentValues {
    /// Closes the panel that a view is in
    @Entry var closePanel: @MainActor () -> Void = {}
    /// Tells the sheet how tall its content wants to be. Its list fills whatever it is pulled to.
    @Entry var panelHeight: @MainActor (Double) -> Void = { _ in }
}

extension View {
    /// A sheet of iOS, as tall as what is in it
    func glassPanel(isPresented: Binding<Bool>, onClosed: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> some View) -> some View {
        sheet(isPresented: isPresented, onDismiss: onClosed) {
            Fitted { content() }.environment(\.closePanel) { isPresented.wrappedValue = false }
        }
    }
}

extension View {
    /// A sheet of iOS for a long list. It floats as glass, and pulled up it fills the screen, as sheets do.
    func listPanel(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        sheet(isPresented: isPresented) {
            content()
                .environment(\.closePanel) { isPresented.wrappedValue = false }
                .presentationDetents([.fraction(0.7), .large])
                .presentationDragIndicator(.visible)
        }
    }
}

extension View {
    /// A sheet of iOS that grows out of this view and goes back into it
    func growingPanel(isPresented: Binding<Bool>, onReturn: @escaping () -> Void, onClosed: @escaping () -> Void, @ViewBuilder content: @escaping () -> some View) -> some View {
        background { GrowingPanel(isPresented: isPresented, onReturn: onReturn, onClosed: onClosed, content: content).accessibilityHidden(true) }
    }
}

/// Lies behind the button, as large as that. For iOS the sheet comes out of this empty view, so the button itself never goes away:
/// it hides what a sheet grows from until some time after the sheet has closed.
private struct GrowingPanel<Content: View>: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Binding var isPresented: Bool
    /// It has nearly gone back into the view
    let onReturn: () -> Void
    let onClosed: () -> Void
    @ViewBuilder let content: () -> Content

    func makeUIViewController(context: Context) -> PanelSource { PanelSource() }

    func updateUIViewController(_ source: PanelSource, context: Context) {
        source.onClosed = {
            isPresented = false
            onClosed()
        }
        source.onReturn = onReturn
        source.onPull = { isPresented = false }
        if isPresented, !source.isOpen || source.isClosing {
            source.open(AnyView(Hosted { content() }.environment(app).environment(engine).environment(\.closePanel) { isPresented = false }))
        } else if !isPresented { source.close() }
    }
}

final class PanelSource: UIViewController, UISheetPresentationControllerDelegate, UIGestureRecognizerDelegate {
    /// iOS closes a sheet that came out of a button on every pull down, however short. Which way of keeping it open works is up to the tests.
    enum Pull: String { case own, plain, late }
    #if DEBUG
    static let way = CommandLine.arguments.lazy.compactMap { $0.hasPrefix("--pull-") ? Pull(rawValue: String($0.dropFirst(7))) : nil }.first ?? .own
    #else
    static let way = Pull.own
    #endif
    /// It was pulled far enough
    var onPull: () -> Void = {}
    /// The list in it is not at its start, and scrolls instead
    private var scrolls = false

    private func zoom(_ sheet: UIViewController) {
        // Only a flick is left to iOS, which lets it shrink towards the button under the finger
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { [weak self] context in self?.isSettled == true && context.willBegin && context.velocity.dy > 700 }
        sheet.preferredTransition = .zoom(options: options) { [weak self] _ in self?.view }
    }

    private func settled(_ sheet: UIViewController) {
        isSettled = true
        if Self.way == .plain { sheet.preferredTransition = nil }
    }

    private func watch(_ sheet: UIViewController) {
        guard Self.way != .plain else { return }
        sheet.isModalInPresentation = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pulled))
        pan.delegate = self
        pan.cancelsTouchesInView = false
        sheet.view.addGestureRecognizer(pan)
    }

    @objc private func pulled(_ pan: UIPanGestureRecognizer) {
        let way = pan.translation(in: view.window).y, speed = pan.velocity(in: view.window).y
        switch pan.state {
        case .began:
            var part = pan.view?.hitTest(pan.location(in: pan.view), with: nil)
            while let current = part, !(current is UIScrollView) { part = current.superview }
            scrolls = (part as? UIScrollView).map { $0.contentOffset.y > 1 - $0.adjustedContentInset.top } ?? false
        case .changed where Self.way == .late: presentedViewController?.isModalInPresentation = scrolls || way < 80
        case .ended where !scrolls && Self.way == .own && (way > 80 && speed > -100 || way > 20 && speed > 700): onPull()
        default: break
        }
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    nonisolated static let space = "panel"
    var onReturn: () -> Void = {}
    var onClosed: () -> Void = {}
    private(set) var isOpen = false
    private(set) var isClosing = false
    /// It has arrived. Until then no pull may take it away.
    private var isSettled = false
    /// Was asked for again while it still closed
    private var waiting: AnyView?
    private var height = 340.0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
    }

    func open(_ content: AnyView) {
        guard !isClosing else { return waiting = content }
        isOpen = true
        isSettled = false
        let content = content.padding(.top, 26)
        let width = view.window?.bounds.width ?? 402
        height = UIHostingController(rootView: content.fixedSize(horizontal: false, vertical: true)).sizeThatFits(in: CGSize(width: width, height: 2000)).height
        let sheet = UIHostingController(rootView: content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .coordinateSpace(.named(Self.space))
            .environment(\.panelHeight) { [weak self] in self?.sized($0) })
        // The glass of the sheet
        sheet.view.backgroundColor = .clear
        zoom(sheet)
        watch(sheet)
        sheet.modalPresentationStyle = .pageSheet
        if let shape = sheet.sheetPresentationController {
            shape.detents = [.custom(identifier: .init("content")) { [weak self] _ in self.map { CGFloat($0.height) } }]
            shape.prefersGrabberVisible = true
            shape.delegate = self
        }
        // Not in the middle of an update of the views
        Task { present(sheet, animated: true) { self.settled(sheet) } }
    }

    private func sized(_ new: Double) {
        guard new > 0, abs(new - height) > 0.5 else { return }
        height = new
        guard let shape = presentedViewController?.sheetPresentationController else { return }
        shape.animateChanges { shape.invalidateDetents() }
    }

    func close() {
        waiting = nil
        guard isOpen, !isClosing else { return }
        isClosing = true
        Task {
            if let sheet = presentedViewController, !sheet.isBeingDismissed { zoom(sheet) }
            goes()
            // It may be gone by a pull already
            if presentedViewController != nil { dismiss(animated: true) { self.closed() } } else { closed() }
        }
    }

    /// Only its glass goes back into the button. The words in it fade, and the buttons do not wait for the very end.
    private func goes() {
        guard let sheet = presentedViewController else { return }
        UIView.animate(withDuration: 0.16) { sheet.view.alpha = 0 }
        Task {
            try? await Task.sleep(for: .milliseconds(260))
            if waiting == nil { onReturn() }
        }
    }

    func presentationControllerWillDismiss(_ controller: UIPresentationController) {
        guard !isClosing else { return }
        guard let coordinator = controller.presentedViewController.transitionCoordinator, coordinator.isInteractive else { return goes() }
        coordinator.notifyWhenInteractionChanges { [weak self] context in if !context.isCancelled { self?.goes() } }
    }

    func presentationControllerDidDismiss(_ controller: UIPresentationController) { closed() }

    private func closed() {
        guard isOpen else { return }
        (isOpen, isClosing, isSettled) = (false, false, false)
        if let content = waiting {
            waiting = nil
            return open(content)
        }
        onClosed()
    }
}

/// Makes the sheet as tall as its content
private struct Fitted<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height = 340.0
    @State private var isTyping = false

    var body: some View {
        GeometryReader { space in
            VStack(spacing: 0) { content }
                .padding(.top, 26)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { new in
                    if new > 0, new != height, !isTyping { height = new }
                }
                // Measured in more room than the sheet has now; only the keyboard makes that less
                .frame(height: isTyping ? space.size.height : 640, alignment: .top)
        }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isTyping = false }
    }
}

/// The title of a panel
struct PanelTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.headline).padding(.bottom, 10).accessibilityAddTraits(.isHeader) }
}

/// A list in a panel, as tall as its rows up to a limit
struct PanelList<Content: View>: View {
    var limit = 440.0
    @ViewBuilder let content: Content
    @State private var height = 200.0

    var body: some View {
        ScrollView {
            VStack(spacing: 2) { content }
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .frame(maxHeight: min(height, limit))
    }
}

/// A row to tap in a panel
struct PanelRow<Label: View>: View {
    @Environment(\.theme) private var theme
    var isSelected = false
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .background(isSelected ? AnyShapeStyle(Color.primary.opacity(0.1)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: Corner.block))
                .contentShape(.rect(cornerRadius: Corner.block))
        }
        .buttonStyle(Sinking())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
