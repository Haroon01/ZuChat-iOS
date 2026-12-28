import SwiftUI
import ZuChatCore

/// Every chat of the current assistant, with choices for several at once
struct HistoryPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var selected: Set<ID> = []
    @State private var isSelecting = false
    @State private var asksDelete = false
    @State private var asksDeleteAll = false

    var body: some View {
        let chats = engine.chats.filter { $0.assistantID == engine.settings.assistantID }
            .sorted { ($0.isPinned ? 1 : 0, $0.updatedAt) > ($1.isPinned ? 1 : 0, $1.updatedAt) }
        List {
            ForEach(chats) { chat in
                row(chat)
                    .listRowBackground(selected.contains(chat.id) ? theme.bubble : theme.card)
                    .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { app.remove(chat.id) } }
            }
        }
        .overlay { if chats.isEmpty { ContentUnavailableView("No conversations", systemImage: "bubble") } }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle(isSelecting ? "\(selected.count) selected" : "Chat History")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            if isSelecting {
                ToolbarItem(placement: .topBarLeading) { Button("Exit selection", systemImage: "xmark", action: finish) }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Select All", systemImage: "checklist") { selected = selected.count == chats.count ? [] : Set(chats.map(\.id)) }
                    Button("Delete", systemImage: "trash", role: .destructive) { asksDelete = true }.disabled(selected.isEmpty)
                }
            } else {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Search Messages", systemImage: "magnifyingglass") { app.path.append(.search) }
                    Button("Select", systemImage: "checkmark.circle") { withAnimation { isSelecting = true } }.disabled(chats.isEmpty)
                    Button("Delete All", systemImage: "trash") { asksDeleteAll = true }.disabled(chats.isEmpty)
                }
            }
        }
        .confirmation("Confirm Delete", isPresented: $asksDelete, message: "The \(selected.count) selected conversations will be deleted. This can't be undone.") {
            selected.forEach(app.remove)
            finish()
        }
        .confirmation(
            "Delete All Conversations", isPresented: $asksDeleteAll,
            message: "Are you sure you want to delete all conversations of \(engine.settings.assistant.title)? This action cannot be undone."
        ) { chats.map(\.id).forEach(app.remove) }
    }

    private func finish() {
        withAnimation {
            isSelecting = false
            selected = []
        }
    }

    private func row(_ chat: ChatSummary) -> some View {
        HStack(spacing: 12) {
            if isSelecting {
                Image(systemName: selected.contains(chat.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(selected.contains(chat.id) ? theme.accent : .secondary)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(chat.title.nonBlank ?? "New Conversation").font(.body.weight(.medium)).lineLimit(1)
                Text(chat.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if !isSelecting {
                Button(chat.isPinned ? "Unpin" : "Pin", systemImage: chat.isPinned ? "pin.fill" : "pin") { withAnimation { engine.pin(chat.id, !chat.isPinned) } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(chat.isPinned ? theme.accent : .secondary)
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            if isSelecting { toggle(chat.id) } else { Task { await app.open(chat.id) } }
        }
        .onLongPressGesture {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation { isSelecting = true }
            toggle(chat.id)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected.contains(chat.id) ? [.isButton, .isSelected] : .isButton)
    }

    private func toggle(_ id: ID) { if selected.contains(id) { selected.remove(id) } else { selected.insert(id) } }
}
