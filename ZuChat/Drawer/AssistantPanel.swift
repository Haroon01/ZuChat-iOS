import SwiftUI
import ZuChatCore

/// The assistants to choose from, in the sheet that the assistant button opens
struct AssistantPanel: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @Environment(\.panelHeight) private var tell
    let selected: ID
    let onSelect: (ID) -> Void
    let onEdit: (ID) -> Void
    let onAdd: () -> Void
    @State private var tags: Set<ID> = []

    var body: some View {
        VStack(spacing: 8) {
            Text("Assistants").font(.headline).accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    Button("New Assistant", systemImage: "plus") { onAdd() }
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.medium))
                        .buttonStyle(.plain)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                        .padding(.trailing, Corner.boxGap + 4)
                }
            if !engine.settings.tags.isEmpty { TagFilter(tags: $tags).padding(.horizontal, 12) }
            let shown = engine.settings.assistants.filter { tags.isEmpty || !tags.isDisjoint(with: $0.tags) }
            // Known before it is drawn, so that the sheet opens at its height
            let height = min(Double(shown.count) * 56 + 20, 480)
            ScrollView {
                VStack(spacing: 2) { ForEach(shown) { row($0) } }
                .padding(.horizontal, Corner.boxGap)
                .padding(.bottom, 22)
            }
            .frame(minHeight: 0, idealHeight: height, maxHeight: .infinity)
            .onGeometryChange(for: Double.self) { $0.frame(in: .named(PanelSource.space)).minY + height } action: { tell($0) }
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ assistant: Assistant) -> some View {
        HStack(spacing: 0) {
            Button { onSelect(assistant.id) } label: {
                HStack(spacing: 12) {
                    AvatarView(name: assistant.title, avatar: assistant.avatar, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(assistant.title).font(.body.weight(.medium)).lineLimit(1)
                        if assistant.id == selected { Text("Current Assistant").font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
                .frame(height: 54)
                .contentShape(.rect)
            }
            Button("Edit \(assistant.title)", systemImage: "info.circle") { onEdit(assistant.id) }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .frame(width: 48, height: 54)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(assistant.id == selected ? AnyShapeStyle(Color.primary.opacity(0.1)) : AnyShapeStyle(.clear), in: .capsule)
        .accessibilityAddTraits(assistant.id == selected ? .isSelected : [])
    }
}
