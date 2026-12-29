import SwiftUI
import ZuChatCore

extension EnvironmentValues {
    /// Closes the panel that a view is in
    @Entry var closePanel: @MainActor () -> Void = {}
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
    func growingPanel(isPresented: Binding<Bool>, onClosed: @escaping () -> Void, @ViewBuilder content: @escaping () -> some View) -> some View {
        background { GrowingPanel(isPresented: isPresented, onClosed: onClosed, content: content).accessibilityHidden(true) }
    }
}

/// Lies behind the button, as large as that. For iOS the sheet comes out of this empty view, so the button itself never goes away:
/// it hides what a sheet grows from until some time after the sheet has closed.
private struct GrowingPanel<Content: View>: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Binding var isPresented: Bool
    let onClosed: () -> Void
    @ViewBuilder let content: () -> Content

    func makeUIViewController(context: Context) -> PanelSource { PanelSource() }

    func updateUIViewController(_ source: PanelSource, context: Context) {
        source.onClosed = {
            isPresented = false
            onClosed()
        }
        if isPresented, !source.isOpen {
            source.open(AnyView(Hosted { content() }.environment(app).environment(engine).environment(\.closePanel) { isPresented = false }))
        } else if !isPresented { source.close() }
    }
}

final class PanelSource: UIViewController, UISheetPresentationControllerDelegate {
    var onClosed: () -> Void = {}
    private(set) var isOpen = false
    private var isClosing = false
    private var height = 340.0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
    }

    func open(_ content: AnyView) {
        isOpen = true
        let content = content.padding(.top, 26)
        let width = view.window?.bounds.width ?? 402
        height = UIHostingController(rootView: content).sizeThatFits(in: CGSize(width: width, height: 2000)).height
        let sheet = UIHostingController(rootView: content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { [weak self] in self?.sized($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        // The glass of the sheet
        sheet.view.backgroundColor = .clear
        // Only the pull of the sheet itself closes it. The one that comes with this way of opening would take it away in the middle of that.
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { _ in false }
        sheet.preferredTransition = .zoom(options: options) { [weak self] _ in self?.view }
        sheet.modalPresentationStyle = .pageSheet
        if let shape = sheet.sheetPresentationController {
            shape.detents = [.custom(identifier: .init("content")) { [weak self] _ in self.map { CGFloat($0.height) } }]
            shape.prefersGrabberVisible = true
            shape.delegate = self
        }
        // Not in the middle of an update of the views
        Task { present(sheet, animated: true) }
    }

    private func sized(_ new: Double) {
        guard new > 0, abs(new - height) > 0.5 else { return }
        height = new
        guard let shape = presentedViewController?.sheetPresentationController else { return }
        shape.animateChanges { shape.invalidateDetents() }
    }

    func close() {
        guard isOpen, !isClosing else { return }
        isClosing = true
        Task {
            // It may be gone by a pull already
            if presentedViewController != nil { dismiss(animated: true) { self.closed() } } else { closed() }
        }
    }

    func presentationControllerDidDismiss(_ controller: UIPresentationController) { closed() }

    private func closed() {
        guard isOpen else { return }
        (isOpen, isClosing) = (false, false)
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
