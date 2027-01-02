import SwiftUI
import ZuChatCore

/// One model in the sheet. Apart, so that only this row is drawn again when it goes offline.
struct ModelRow: View {
    @Environment(Engine.self) private var engine
    let model: Model
    let name: String
    /// Where the models of many companies are mixed
    let showsIcon: Bool
    let isChosen: Bool
    let isFavourite: Bool
    let thinking: Binding<ReasoningLevel>?
    let onSelect: () -> Void
    let onStar: () -> Void

    var body: some View {
        let isOffline = engine.uptime.isOffline(model)
        VStack(spacing: 0) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    if showsIcon { ModelIcon(name: model.slug, size: 24).grayscale(isOffline ? 1 : 0).opacity(isOffline ? 0.4 : 1) }
                    Text(name).foregroundStyle(isOffline ? .tertiary : .primary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    if isOffline { Text("Offline").font(.subheadline).foregroundStyle(.secondary) } else if let price = model.price { PriceSigns(step: price.step) }
                    ModelTick(isShown: isChosen)
                }
                .padding(.horizontal, 16)
                // A long name takes two lines
                .padding(.vertical, 6)
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isOffline)
            .accessibilityLabel(name)
            .accessibilityValue(isOffline ? "Offline" : model.price.map { PriceSigns.words($0.step) } ?? "")
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            if isChosen { more.transition(.opacity) }
        }
        .modifier(Seen(isLazy: showsIcon) { if $0 { engine.uptime.appeared(model) } else { engine.uptime.disappeared(model) } })
    }

    /// What it can do, whether it is a favourite, and how hard it thinks
    @ViewBuilder private var more: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { abilities }.fixedSize()
                VStack(alignment: .leading, spacing: 6) { abilities }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onStar) {
                Image(systemName: isFavourite ? "star.fill" : "star").font(.system(size: 18)).foregroundStyle(isFavourite ? .yellow : .secondary).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Favourite")
            .accessibilityHint(isFavourite ? "Removes it from your favourites" : "Adds it to your favourites")
            .accessibilityAddTraits(isFavourite ? .isSelected : [])
        }
        .padding(.leading, 16)
        .padding(.trailing, 7)
        if let thinking, model.can(.reasoning) {
            ModelLine()
            StrengthRow(level: thinking)
        }
    }

    @ViewBuilder private var abilities: some View {
        if model.input.contains(.image) { ability("Pictures", "photo") }
        if model.can(.tool) { ability("Tools", "wrench") }
        if model.can(.reasoning) { ability("Thinking", "lightbulb") }
    }

    private func ability(_ name: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(name)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

/// Says when a row can be seen. The long lists only make the rows near the screen; under a company all are there.
private struct Seen: ViewModifier {
    let isLazy: Bool
    let onChange: (Bool) -> Void

    func body(content: Content) -> some View {
        if isLazy { content.onAppear { onChange(true) }.onDisappear { onChange(false) } } else { content.onScrollVisibilityChange(threshold: 0.1, onChange).onDisappear { onChange(false) } }
    }
}

/// Opens and closes a group of models
struct GroupRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let count: Int
    let isOpen: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Text(title).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Text("\(count)").monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(isOpen ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary))
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 20)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue("\(count) models, \(isOpen ? "open" : "closed")")
    }
}

/// The line between two rows
struct ModelLine: View {
    var inset = 16.0
    var body: some View { Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5).padding(.leading, inset).accessibilityHidden(true) }
}

/// Marks the one in use. Its room is always kept, so that the prices line up.
struct ModelTick: View {
    @Environment(\.theme) private var theme
    let isShown: Bool
    var body: some View { Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.accent).frame(width: 20).opacity(isShown ? 1 : 0).accessibilityHidden(true) }
}

/// How hard the model in use thinks, with its menu
struct StrengthRow: View {
    @Binding var level: ReasoningLevel

    var body: some View {
        Menu { ThinkingPicker(level: $level).pickerStyle(.inline) } label: {
            HStack(spacing: 10) {
                Text("Thinking strength").foregroundStyle(.primary).frame(maxWidth: .infinity, alignment: .leading)
                Text(level.title).foregroundStyle(.secondary)
                Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(.secondary).frame(width: 20)
            }
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .buttonStyle(Bare())
        .accessibilityLabel("Thinking strength")
        .accessibilityValue(level.title)
    }
}

/// What a message costs, as five dollar signs of which so many are filled
private struct PriceSigns: View {
    let step: Int
    @ScaledMetric(relativeTo: .subheadline) private var width = 9.0

    var body: some View {
        Group {
            if step == 0 { Text("Free").foregroundStyle(.secondary) } else {
                HStack(spacing: 0) {
                    ForEach(1...5, id: \.self) { Text("$").foregroundStyle($0 <= step ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.primary.opacity(0.2))).frame(width: width) }
                }
                .fontWeight(.medium)
                .fontDesign(.rounded)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .fixedSize()
    }

    static func words(_ step: Int) -> String { step == 0 ? "Free" : "Price \(step) of 5" }
}
