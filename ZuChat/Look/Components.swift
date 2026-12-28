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
        Form {
            Group { content }.listRowBackground(theme.card)
        }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(isInline ? .inline : .large)
        .scrollDismissesKeyboard(.interactively)
    }
}

extension View {
    /// The glass button of iOS itself, which swells and lights up under the finger
    func glassButton(_ glass: Glass, _ shape: ButtonBorderShape = .capsule) -> some View { buttonStyle(.glass(glass)).buttonBorderShape(shape) }
}

/// For plain icons in a chat, which is no place for glass: they give way under the finger and spring back
struct Springy: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.1 : 0), in: .circle)
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .animation(.spring(duration: 0.28, bounce: 0.45), value: configuration.isPressed)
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
        "bell": .red, "bell.slash": .red, "exclamationmark.triangle": .orange, "sun.max": .orange, "moon": .indigo, "circle.lefthalf.filled": .indigo, "moon.stars": .indigo,
        "person.2": .orange, "paintbrush": .cyan, "textformat.size": .blue, "sparkles": .purple, "cloud": .blue, "externaldrive": .green, "internaldrive": .gray, "info": .gray,
        "bubble.left": .green, "bolt": .orange, "brain": .pink, "text.quote": .blue, "square.and.arrow.up": .blue, "square.and.arrow.down": .green,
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
            Slider(value: $value, in: range, step: step) { Text(title) }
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
            TextField(prompt, text: $text, axis: axis).accessibilityLabel(title)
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
        .glassEffect(isSelected ? .regular.tint(theme.accent).interactive() : theme.glass.interactive(), in: .capsule)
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

/// Text that can be copied piece by piece, unlike SwiftUI's own
struct SelectableText: UIViewRepresentable {
    let text: String
    var isMonospaced = false

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.backgroundColor = .clear
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 16, left: 14, bottom: 32, right: 14)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        let body = UIFont.preferredFont(forTextStyle: .body)
        view.font = isMonospaced ? .monospacedSystemFont(ofSize: body.pointSize - 3, weight: .regular) : body
        view.textColor = .label
        if view.text != text { view.text = text }
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 24)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// Failed requests, over the message box
struct FailureCards: View {
    @Environment(Engine.self) private var engine
    let chatID: ID?

    var body: some View {
        let failures = engine.failures.filter { $0.chatID == nil || $0.chatID == chatID }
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
            VStack(alignment: .leading, spacing: 3) {
                Text(failure.title).font(.subheadline.weight(.semibold))
                Text(failure.message).font(.footnote).foregroundStyle(.secondary).lineLimit(isOpen ? 12 : 3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture { withAnimation(.snappy) { isOpen.toggle() } }
            Button("Copy error message", systemImage: "doc.on.doc") { UIPasteboard.general.string = "\(failure.title)\n\(failure.message)" }
            Button("Dismiss error", systemImage: "xmark") { withAnimation { engine.dismiss(failure) } }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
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
