import SwiftUI

extension EnvironmentValues {
    /// Closes the panel that a view is in
    @Entry var closePanel: @MainActor () -> Void = {}
}

extension View {
    /// A sheet of iOS, as tall as what is in it. iOS itself lets its glass flow out of the button and back into it.
    /// - Parameter grows: false where no button opens it
    func glassPanel(isPresented: Binding<Bool>, grows: Bool = true, onClosed: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> some View) -> some View {
        modifier(PanelOpener(isPresented: isPresented, grows: grows, onClosed: onClosed, panel: content))
    }
}

private struct PanelOpener<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    let grows: Bool
    let onClosed: (() -> Void)?
    @ViewBuilder let panel: () -> Panel
    @Namespace private var space

    func body(content: Content) -> some View {
        if grows {
            content
                .matchedTransitionSource(id: "panel", in: space)
                .sheet(isPresented: $isPresented, onDismiss: onClosed) { fitted.navigationTransition(.zoom(sourceID: "panel", in: space)) }
        } else {
            content.sheet(isPresented: $isPresented, onDismiss: onClosed) { fitted }
        }
    }

    private var fitted: some View { Fitted { panel() }.environment(\.closePanel) { isPresented = false } }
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

/// Where a view is in the window, asked for only when it is needed
@MainActor final class Place {
    weak var view: UIView?
    var frame: CGRect { view.map { $0.convert($0.bounds, to: nil) } ?? .zero }
}

struct PlaceReader: UIViewRepresentable {
    let place: Place

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { place.view = view }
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
