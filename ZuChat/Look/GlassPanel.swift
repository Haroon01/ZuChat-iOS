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
