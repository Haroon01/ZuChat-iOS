import SwiftUI
import ZuChatCore

/// The assistants to choose from, in a sheet of iOS as tall as its list. Pulled up it fills the screen, as sheets do.
struct AssistantsSheet: View {
    @Environment(Engine.self) private var engine
    let selected: ID
    /// The height of the screen. A longer list opens at three quarters of it.
    let room: Double
    let onSelect: (ID) -> Void
    let onEdit: (ID) -> Void
    let onAdd: () -> Void
    @State private var tags: Set<ID> = []
    /// Of the list with the bar above it, as iOS has laid it out
    @State private var height: Double?
    @State private var isFull = false

    var body: some View {
        let shown = engine.settings.assistants.filter { tags.isEmpty || !tags.isDisjoint(with: $0.tags) }
        // Until it is laid out, about what it will be
        let fitted = PresentationDetent.height(min(height ?? Double(shown.count) * 60 + 76, room * 0.75))
        NavigationStack {
            List {
                Group {
                    if !engine.settings.tags.isEmpty { TagFilter(tags: $tags).listRowSeparator(.hidden) }
                    ForEach(shown) { row($0) }
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            #if DEBUG
            .onScrollGeometryChange(for: String.self) { "content \($0.contentSize) insets \($0.contentInsets.top) \($0.contentInsets.bottom) container \($0.containerSize) offset \($0.contentOffset.y)" } action: { _, new in
                Diary.note("sheet \(new), room \(room), height \(height ?? -1), full \(isFull)")
            }
            #endif
            .onScrollGeometryChange(for: Double.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in
                if new > 100 { height = new }
            }
            .navigationTitle("Assistants")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("New Assistant", systemImage: "plus", action: onAdd) } }
        }
        .presentationDetents(CommandLine.arguments.contains("--one-height") ? [fitted] : [fitted, .large], selection: Binding { isFull ? .large : fitted } set: { isFull = $0 == .large })
        .presentationDragIndicator(.visible)
    }

    private func row(_ assistant: Assistant) -> some View {
        Button { onSelect(assistant.id) } label: {
            HStack(spacing: 12) {
                AvatarView(name: assistant.title, avatar: assistant.avatar, size: 36)
                Text(assistant.title).lineLimit(1)
                Spacer(minLength: 0)
                if assistant.id == selected { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(assistant.id == selected ? .isSelected : [])
        .contextMenu { Button("Assistant Settings", systemImage: "gearshape") { onEdit(assistant.id) } }
    }
}
