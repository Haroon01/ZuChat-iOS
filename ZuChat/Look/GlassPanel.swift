import SwiftUI

/// The one panel that can be open. It lies over the whole app, takes touches from its first moment on and follows the finger down.
/// The sheets of iOS do not react until they have finished opening.
@MainActor @Observable final class PanelHost {
    struct Item: Identifiable {
        let id: UUID
        /// Where the panel grows from
        let anchor: UnitPoint
        let content: () -> AnyView
        let onClose: () -> Void
    }

    private(set) var item: Item?
    var isOpen: Bool { item != nil }

    func open(_ new: Item) {
        item?.onClose()
        withAnimation(.spring(duration: 0.4, bounce: 0.16)) { item = new }
    }

    func close(_ id: UUID? = nil) {
        guard let old = item, id == nil || id == old.id else { return }
        withAnimation(.spring(duration: 0.32, bounce: 0)) { item = nil }
        old.onClose()
    }
}

extension EnvironmentValues {
    /// Closes the panel that a view is in
    @Entry var closePanel: @MainActor () -> Void = {}
}

extension View {
    func glassPanel(isPresented: Binding<Bool>, from anchor: UnitPoint = .bottom, @ViewBuilder content: @escaping () -> some View) -> some View {
        modifier(PanelOpener(isPresented: isPresented, anchor: anchor, panel: { AnyView(content()) }))
    }
}

private struct PanelOpener: ViewModifier {
    @Environment(PanelHost.self) private var host
    @Binding var isPresented: Bool
    let anchor: UnitPoint
    let panel: () -> AnyView
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) {
                if isPresented { host.open(PanelHost.Item(id: id, anchor: anchor, content: panel, onClose: { isPresented = false })) } else { host.close(id) }
            }
            .onDisappear { host.close(id) }
    }
}

/// Draws the open panel
struct PanelLayer: View {
    @Environment(PanelHost.self) private var host
    @Environment(\.theme) private var theme
    let screenCorner: Double

    var body: some View {
        ZStack(alignment: .bottom) {
            if let item = host.item {
                Color.black.opacity(theme.isDark ? 0.3 : 0.12)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture { host.close() }
                    .transition(.opacity)
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                Panel(corner: Corner.inside(screenCorner, gap: Corner.boxGap), onClose: { host.close() }) { item.content() }
                    .id(item.id)
                    .transition(.scale(scale: 0.25, anchor: item.anchor).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        // Down to the edge of the screen, but above the keyboard
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

private struct Panel<Content: View>: View {
    @Environment(\.theme) private var theme
    let corner: Double
    let onClose: @MainActor () -> Void
    @ViewBuilder let content: Content
    @State private var pull = 0.0

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(.tertiary).frame(width: 36, height: 5).padding(.top, 8).padding(.bottom, 10).accessibilityHidden(true)
            content.environment(\.closePanel, onClose)
        }
        .frame(maxWidth: .infinity)
        .clipShape(.rect(cornerRadius: corner))
        .background(theme.background.opacity(0.4), in: .rect(cornerRadius: corner))
        .glassEffect(theme.glass, in: .rect(cornerRadius: corner))
        .contentShape(.rect(cornerRadius: corner))
        .offset(y: pull)
        .gesture(PullDown { pull = $0 } onEnd: { way, speed in
            if way > 110 || speed > 450 { onClose() } else { withAnimation(.spring(duration: 0.3, bounce: 0)) { pull = 0 } }
        })
        .padding(Corner.boxGap)
        .padding(.top, 50)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onClose() }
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
                .background(isSelected ? AnyShapeStyle(theme.bubble.opacity(0.7)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: Corner.block))
                .contentShape(.rect(cornerRadius: Corner.block))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
