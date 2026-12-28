import SwiftUI

/// The one panel that can be open. It lies over the whole app, takes touches from its first moment on and follows the finger down.
/// It is a single piece of glass that grows out of the button that opened it, and goes back into it.
@MainActor @Observable final class PanelHost {
    struct Item {
        /// Belongs to the view that opened it
        let id: UUID
        let turn: Int
        /// The button, in the window
        let source: CGRect
        /// Stays where the button is instead of filling the width of the screen
        let staysInPlace: Bool
        let content: () -> AnyView
        let onClose: () -> Void
    }

    private(set) var item: Item?
    /// Grown, or growing
    private(set) var isOut = false
    @ObservationIgnored private var turns = 0
    var isOpen: Bool { item != nil && isOut }

    func open(_ id: UUID, from source: CGRect, staysInPlace: Bool, content: @escaping () -> AnyView, onClose: @escaping () -> Void) {
        let old = item
        turns += 1
        isOut = false
        item = Item(id: id, turn: turns, source: source, staysInPlace: staysInPlace, content: content, onClose: onClose)
        if old?.id != id { old?.onClose() }
    }

    /// Once the panel knows its size
    func grow(_ turn: Int) {
        guard item?.turn == turn, !isOut else { return }
        withAnimation(.spring(duration: 0.42, bounce: 0.2)) { isOut = true }
    }

    func close(_ id: UUID? = nil) {
        guard let old = item, isOut, id == nil || id == old.id else { return }
        withAnimation(.spring(duration: 0.34, bounce: 0.08), completionCriteria: .logicallyComplete) { isOut = false } completion: {
            if self.item?.turn == old.turn, !self.isOut { self.item = nil }
        }
        old.onClose()
    }
}

extension EnvironmentValues {
    /// Closes the panel that a view is in
    @Entry var closePanel: @MainActor () -> Void = {}
}

extension View {
    /// Goes on the button that opens the panel, as the panel grows out of it
    func glassPanel(isPresented: Binding<Bool>, staysInPlace: Bool = false, @ViewBuilder content: @escaping () -> some View) -> some View {
        modifier(PanelOpener(isPresented: isPresented, staysInPlace: staysInPlace, panel: { AnyView(content()) }))
    }
}

private struct PanelOpener: ViewModifier {
    @Environment(PanelHost.self) private var host
    @Binding var isPresented: Bool
    let staysInPlace: Bool
    let panel: () -> AnyView
    @State private var id = UUID()
    @State private var place = Place()

    func body(content: Content) -> some View {
        content
            // The panel takes the place of the button
            .opacity(staysInPlace && host.isOut && host.item?.id == id ? 0 : 1)
            .background { PlaceReader(place: place) }
            .onChange(of: isPresented) {
                if isPresented {
                    host.open(id, from: place.frame, staysInPlace: staysInPlace, content: panel, onClose: { isPresented = false })
                } else { host.close(id) }
            }
            .onDisappear { host.close(id) }
    }
}

/// Where a view is in the window, asked for only when it is needed
@MainActor private final class Place {
    weak var view: UIView?
    var frame: CGRect { view.map { $0.convert($0.bounds, to: nil) } ?? .zero }
}

private struct PlaceReader: UIViewRepresentable {
    let place: Place

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { place.view = view }
}

/// Draws the open panel
struct PanelLayer: View {
    @Environment(PanelHost.self) private var host
    @Environment(\.theme) private var theme
    let screenCorner: Double

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .topLeading) {
                if let item = host.item {
                    Color.black.opacity(!host.isOut ? 0 : item.staysInPlace ? 0.02 : theme.isDark ? 0.3 : 0.12)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { host.close() }
                        .allowsHitTesting(host.isOut)
                        .accessibilityLabel("Close")
                        .accessibilityAddTraits(.isButton)
                    let origin = space.frame(in: .global).origin
                    GrowingPanel(
                        item: item, isOut: host.isOut, size: space.size, source: item.source.offsetBy(dx: -origin.x, dy: -origin.y),
                        corner: item.staysInPlace ? Corner.box : Corner.inside(screenCorner, gap: Corner.boxGap),
                        onReady: { host.grow(item.turn) }, onClose: { host.close() }
                    )
                    .id(item.turn)
                }
            }
        }
        // Down to the edge of the screen, but above the keyboard
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

private struct GrowingPanel: View {
    let item: PanelHost.Item
    let isOut: Bool
    let size: CGSize
    let source: CGRect
    let corner: Double
    let onReady: @MainActor () -> Void
    let onClose: @MainActor () -> Void
    @State private var height = 0.0
    @State private var pull = Pull()

    var body: some View {
        let gap = Corner.boxGap
        let bottom = item.staysInPlace ? source.maxY : size.height - gap
        let width = item.staysInPlace ? source.width : size.width - 2 * gap
        let room = max(100, bottom - 50)
        let target = CGRect(x: item.staysInPlace ? source.minX : gap, y: bottom - height, width: width, height: height)
        // Rows scrolled off the screen or a closed list have no useful place
        let isVisible = source.width > 0 && CGRect(origin: .zero, size: size).intersects(source)
        let start = isVisible ? source : CGRect(x: target.midX - 60, y: target.maxY - 44, width: 120, height: 44)
        VStack(spacing: 0) {
            Capsule().fill(.tertiary).frame(width: 36, height: 5).padding(.top, 8).padding(.bottom, 10).accessibilityHidden(true)
            item.content().environment(\.closePanel, onClose)
        }
        .frame(width: width)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { new in
            guard new > 0, new != height else { return }
            if height == 0 || !isOut { height = new } else { withAnimation(.snappy) { height = new } }
            Task { onReady() }
        }
        .frame(width: width, height: room, alignment: .top)
        .modifier(Follows(pull: pull, progress: isOut ? 1 : 0, start: start, target: target, corner: corner))
        .gesture(PullDown { pull.way = $0 } onEnd: { way, speed in
            if way > 90 || speed > 400 { onClose() } else { withAnimation(.spring(duration: 0.35, bounce: 0.2)) { pull.way = 0 } }
        })
        .allowsHitTesting(isOut)
        .onChange(of: isOut) { if !isOut { withAnimation(.spring(duration: 0.34, bounce: 0.08)) { pull.way = 0 } } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onClose() }
    }
}

/// How far a finger has pulled the panel down
@MainActor @Observable private final class Pull { var way = 0.0 }

/// Reads the finger here, so that the rows of the panel are not done again for each frame
private struct Follows: ViewModifier {
    let pull: Pull
    let progress: Double
    let start: CGRect
    let target: CGRect
    let corner: Double

    func body(content: Content) -> some View {
        content.modifier(Growing(progress: progress, start: start, target: target, corner: corner)).modifier(Down(way: pull.way))
    }

    private struct Down: ViewModifier {
        let way: Double
        func body(content: Content) -> some View { content.offset(y: way) }
    }
}

/// One piece of glass on its way from the button's shape to the panel's
private struct Growing: ViewModifier, Animatable {
    @Environment(\.theme) private var theme
    var progress: Double
    var start: CGRect
    var target: CGRect
    let corner: Double

    var animatableData: AnimatablePair<Double, CGRect.AnimatableData> {
        get { AnimatablePair(progress, target.animatableData) }
        set {
            progress = newValue.first
            target.animatableData = newValue.second
        }
    }

    func body(content: Content) -> some View {
        let p = max(progress, 0)
        // The spring may stretch the panel upwards a little, but not over the sides of the screen
        let side = min(p, 1)
        let width = start.width + (target.width - start.width) * side, height = max(1, start.height + (target.height - start.height) * p)
        let x = start.minX + (target.minX - start.minX) * side, end = start.maxY + (target.maxY - start.maxY) * side
        let round = min(start.width, start.height) / 2, shape = RoundedRectangle(cornerRadius: round + (corner - round) * side)
        let shown = min(max((p - 0.2) / 0.5, 0), 1)
        return content
            .scaleEffect(max(0.2, width / max(target.width, 1)), anchor: .top)
            .opacity(shown)
            .blur(radius: (1 - shown) * 6)
            .frame(width: width, height: height, alignment: .top)
            .clipShape(shape)
            .glassEffect(theme.glass.interactive(), in: shape)
            .contentShape(shape)
            .offset(x: x, y: end - height)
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
        .buttonStyle(Sinking())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
