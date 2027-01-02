import SwiftUI
import ZuChatCore

/// The frame of every settings page: a large title over grouped cards
struct Page<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let isInline: Bool
    @ViewBuilder var content: Content

    init(_ title: String, isInline: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.isInline = isInline
        self.content = content()
    }

    var body: some View {
        Group {
            if Trial.kind == "scroll" {
                ScrollView { VStack(alignment: .leading, spacing: 16) { content }.padding(20) }
            } else {
                Form { Group { content }.listRowBackground(theme.card) }
            }
        }
        .onAppear { Trial.begin() }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(isInline || Trial.kind == "inline" ? .inline : .large)
        .scrollDismissesKeyboard(Trial.kind == "never" ? .never : Trial.kind == "immediately" ? .immediately : .interactively)
    }
}

extension View {
    /// The glass button of iOS itself, which swells and lights up under the finger
    func glassButton(_ glass: Glass, _ shape: ButtonBorderShape = .capsule) -> some View { buttonStyle(.glass(glass)).buttonBorderShape(shape) }
}

extension View {
    /// The glass of iOS for what floats and can be touched: it lights up and gives way under a finger
    func touchGlass(_ tint: Color? = nil, in shape: some Shape = .capsule) -> some View { modifier(TouchGlass(tint: tint, shape: shape)) }
}

private struct TouchGlass<S: Shape>: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let tint: Color?
    let shape: S

    func body(content: Content) -> some View {
        // Let go as soon as the finger moves the whole screen: iOS would leave the glass pulled out of its shape
        content.glassEffect((tint.map { .regular.tint($0) } ?? theme.glass).interactive(!app.isSliding), in: shape)
    }
}

extension View {
    /// An icon at the end of a row, as iOS has them in its own lists: without glass, which is for what floats above the content
    func iconInRow() -> some View { labelStyle(.iconOnly).buttonStyle(.borderless) }
}

/// For plain icons in a chat, which is no place for glass: they swell under the finger as glass does
struct Springy: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.1 : 0), in: .circle)
            .scaleEffect(configuration.isPressed ? 1.18 : 1)
            .animation(.spring(duration: 0.32, bounce: 0.5), value: configuration.isPressed)
    }
}

/// Shows nothing of its own while it is pressed: glass does that itself, and a row must not fade when its menu closes
struct Bare: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// For tiles and rows on glass: they give way a little
struct Sinking: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.spring(duration: 0.28, bounce: 0.4), value: configuration.isPressed)
    }
}

/// A white symbol on a coloured tile, as in the settings of iOS
struct IconTile: View {
    let symbol: String
    var size = 30.0

    var body: some View {
        Image(systemName: symbol)
            .symbolVariant(.fill)
            .font(.system(size: size * 0.52, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background((Self.colors[symbol] ?? .gray).gradient, in: .rect(cornerRadius: size * 0.27))
            .accessibilityHidden(true)
    }

    /// The colours that iOS gives to the same things
    private static let colors: [String: Color] = [
        "bell": .red, "bell.slash": .red, "exclamationmark.triangle": .orange, "moon.stars": .indigo,
        "person.2": .orange, "textformat.size": .blue, "sparkles": .purple, "cloud": .blue, "externaldrive": .green, "internaldrive": .gray, "info": .gray,
        "key": .orange, "bubble.left": .green, "bolt": .teal, "brain": .pink, "text.quote": .blue, "square.and.arrow.up": .blue, "square.and.arrow.down": .green,
        "curlybraces": .orange, "clock": .black, "clipboard": .blue, "questionmark.bubble": .green, "calendar": .red, "chart.xyaxis.line": .teal,
        "message": .green, "bubble.left.and.bubble.right": .green, "arrow.up": .blue, "arrow.down": .green, "tray.full": .orange, "scope": .purple,
        "chevron.left.forwardslash.chevron.right": .black, "arrow.triangle.branch": .orange, "doc.text": .blue,
    ]
}

/// Icon, title and explanation, as in the Android app's cards
struct RowLabel: View {
    let title: String
    var detail: String?
    var symbol: String?
    /// On glass a symbol stands alone, as in the menus of iOS
    let isPlain: Bool

    init(_ title: String, _ detail: String? = nil, symbol: String? = nil, isPlain: Bool = false) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.isPlain = isPlain
    }

    var body: some View {
        HStack(spacing: 14) {
            if let symbol { if isPlain { Image(systemName: symbol).font(.title3).frame(width: 30).accessibilityHidden(true) } else { IconTile(symbol: symbol) } }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 2)
    }
}

/// A row that leads to a page, with what is chosen there at its end
struct PageLink: View {
    let title: String
    var symbol: String?
    var value: String?
    let route: Route

    init(_ title: String, symbol: String? = nil, value: String? = nil, _ route: Route) {
        self.title = title
        self.symbol = symbol
        self.value = value
        self.route = route
    }

    var body: some View {
        NavigationLink(value: route) {
            LabeledContent { if let value { Text(value).lineLimit(1) } } label: { RowLabel(title, symbol: symbol) }
        }
    }
}

struct SwitchRow: View {
    let label: RowLabel
    @Binding var isOn: Bool

    init(_ title: String, _ detail: String? = nil, symbol: String? = nil, isOn: Binding<Bool>) {
        label = RowLabel(title, detail, symbol: symbol)
        _isOn = isOn
    }

    var body: some View { Toggle(isOn: $isOn) { label } }
}

/// A slider with its value shown on the right
struct SliderRow: View {
    @Environment(\.theme) private var theme
    let title: String
    var detail: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                RowLabel(title, detail)
                Spacer()
                Text(format(value))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(theme.fill, in: .capsule)
            }
            Slider(value: $value, in: range, step: step) { Text(title) }.accessibilityValue(format(value))
        }
        .padding(.vertical, 2)
    }
}

/// A label above a text field
struct FieldRow: View {
    let title: String
    var prompt = ""
    var axis = Axis.horizontal
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            if axis == .vertical { LongText(title, prompt: prompt, lines: 1...10, text: $text) } else { TextField(prompt, text: $text).accessibilityLabel(title) }
        }
        .padding(.vertical, 2)
    }
}

struct Chip: View {
    @Environment(\.theme) private var theme
    let text: String
    var symbol: String?
    var isSelected = false

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption) }
            Text(text).lineLimit(1)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .foregroundStyle(isSelected ? theme.onAccent : .primary)
        .background(isSelected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(theme.onGlass), in: .capsule)
        .contentShape(.capsule)
    }
}

/// A small coloured label
struct Badge: View {
    let text: String
    var symbol: String?
    var color = Color.gray

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol) }
            if !text.isEmpty { Text(text) }
        }
        .font(.caption2.weight(.medium))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .foregroundStyle(color)
        .background(color.opacity(0.15), in: .capsule)
    }
}

/// Over the message box while the iPhone is not connected. What was typed stays there.
struct OfflineNotice: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            if !app.connection.isOnline {
                Label("No connection", systemImage: "wifi.slash")
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .glassEffect(.regular, in: .capsule)
                    .accessibilityElement(children: .combine)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .animation(.smooth(duration: 0.3), value: app.connection.isOnline)
    }
}

/// What failed, over the message box. A failed reply says so in the chat, and that a model is offline is an alert.
struct FailureCards: View {
    @Environment(Engine.self) private var engine
    let chatID: ID?

    var body: some View {
        let failures = engine.failures.filter { !$0.isOffline && !$0.isReply && ($0.chatID == nil || $0.chatID == chatID) }
        if !failures.isEmpty {
            VStack(spacing: 8) {
                if failures.count > 1 {
                    Button("Clear all") { withAnimation { failures.forEach(engine.dismiss) } }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                ForEach(failures.suffix(3)) { FailureCard(failure: $0) }
            }
            .padding(.horizontal, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct FailureCard: View {
    @Environment(Engine.self) private var engine
    let failure: Failure
    @State private var isOpen = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(failure.title).font(.subheadline.weight(.semibold))
                    Text(failure.message).font(.footnote).foregroundStyle(.secondary).lineLimit(isOpen ? 12 : 3)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the whole message")
            Button("Copy error message", systemImage: "doc.on.doc") { Clipboard.copy("\(failure.title)\n\(failure.message)") }
            Button("Dismiss error", systemImage: "xmark") { withAnimation { engine.dismiss(failure) } }
        }
        // Plain icons, as the card is glass already
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .padding(14)
        .glassEffect(.regular.tint(.red.opacity(0.12)), in: .rect(cornerRadius: Corner.block))
    }
}

extension Binding where Value: Sendable {
    /// A text field for a number: empty means nil
    static func number(_ value: Binding<Int?>) -> Binding<String> {
        Binding<String> { value.wrappedValue.map(String.init) ?? "" } set: { value.wrappedValue = Int($0.filter(\.isNumber)) }
    }
}

extension Int {
    /// 1.2K, 3.4M
    var short: String {
        switch self {
        case ..<1000: String(self)
        case ..<1_000_000: Self.cut(Double(self) / 1000) + "K"
        default: Self.cut(Double(self) / 1_000_000) + "M"
        }
    }

    private static func cut(_ value: Double) -> String {
        let text = String(format: value < 100 ? "%.1f" : "%.0f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

extension View {
    /// The question before something is deleted for good
    func confirmation(
        _ title: String, isPresented: Binding<Bool>, button: String = "Delete", role: ButtonRole? = .destructive,
        message: String, action: @escaping () -> Void
    ) -> some View {
        alert(title, isPresented: isPresented) {
            Button("Cancel", role: .cancel) {}
            Button(button, role: role, action: action)
        } message: { Text(message) }
    }

    /// Asks for one line of text
    func textPrompt(_ title: String, isPresented: Binding<Bool>, text: Binding<String>, placeholder: String = "", action: @escaping (String) -> Void) -> some View {
        alert(title, isPresented: isPresented) {
            TextField(placeholder, text: text)
            Button("Cancel", role: .cancel) {}
            Button("Save") { action(text.wrappedValue) }
        }
    }
}
