import SwiftUI
import ZuChatCore

/// The chat list under the main screen
struct DrawerView: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var moving: ChatSummary?
    @State private var movesToFolder = false
    @State private var movesToAssistant = false
    @State private var picksAssistant = false
    @State private var renamed: Folder?
    @State private var deleted: Folder?
    @State private var asksName = false
    @State private var asksNickname = false
    @State private var asksDelete = false
    @State private var text = ""

    var body: some View {
        VStack(spacing: 10) {
            BackupCard().padding(.horizontal, 12)
            profile
            history
            folders
            list
            bottom
        }
        .padding(.top, 8)
        .textPrompt("Edit Nickname", isPresented: $asksNickname, text: $text, placeholder: "Please enter nickname") { engine.settings.display.nickname = $0.trimmed }
        .textPrompt(renamed == nil ? "New Folder" : "Rename Folder", isPresented: $asksName, text: $text, placeholder: "Folder name") { name in
            guard let name = name.trimmed.nonBlank else { return }
            if let renamed { engine.rename(renamed, name) } else { engine.addFolder(name) }
        }
        .confirmation(
            "Delete Folder", isPresented: $asksDelete,
            message: "Delete folder \"\(deleted?.name ?? "")\"? Conversations inside will not be deleted, only removed from the folder."
        ) {
            guard let deleted else { return }
            if app.folder == deleted.id { app.folder = nil }
            engine.deleteFolder(deleted.id)
        }
        .sheet(isPresented: $movesToFolder) { FolderSheet(chat: moving) }
        .sheet(isPresented: $movesToAssistant) {
            AssistantSheet(title: "Move to Assistant", selected: moving?.assistantID, edits: false) { id in
                guard let moving else { return }
                engine.move(moving.id, toAssistant: id)
                if moving.id == app.session.id { engine.settings.assistantID = id }
            }
        }
        .sheet(isPresented: $picksAssistant) {
            AssistantSheet(title: "Assistant Settings", selected: engine.settings.assistantID, edits: true) { app.select(assistant: $0) }
        }
    }

    // MARK: Top

    private var profile: some View {
        HStack(spacing: 12) {
            @Bindable var engine = engine
            let name = engine.settings.display.nickname.nonBlank ?? "User"
            AvatarEditor(name: name, avatar: $engine.settings.display.avatar, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    text = engine.settings.display.nickname
                    asksNickname = true
                } label: {
                    HStack(spacing: 6) {
                        Text(name).font(.headline).lineLimit(1)
                        Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edits the nickname")
                Text(greeting).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5...11: "Good morning 👋"
        case 12...17: "Good afternoon 👋"
        case 18...22: "Good evening 👋"
        default: "It's late, take care 👋"
        }
    }

    private var history: some View {
        HStack(spacing: 0) {
            Button { app.path.append(.history) } label: {
                Label("Chat History", systemImage: "clock.arrow.circlepath")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 18)
                    .frame(height: 50)
                    .contentShape(.rect)
            }
            Button("Search Chats", systemImage: "magnifyingglass") { app.path.append(.search) }
                .labelStyle(.iconOnly)
                .frame(width: 54, height: 50)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(theme.card, in: .capsule)
        .padding(.horizontal, 12)
    }

    private var folders: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("Chat", nil, app.folder == nil) { app.folder = nil }
                    ForEach(ownFolders) { folder in
                        chip(folder.name, "folder", app.folder == folder.id) { app.folder = folder.id }
                            .contextMenu {
                                Button("Rename", systemImage: "pencil") {
                                    renamed = folder
                                    text = folder.name
                                    asksName = true
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    deleted = folder
                                    asksDelete = true
                                }
                            }
                    }
                    chip("New", "folder.badge.plus", false) {
                        renamed = nil
                        text = ""
                        asksName = true
                    }
                }
                .padding(.leading, 12)
            }
            Menu("Sort chats", systemImage: "line.3.horizontal.decrease") {
                @Bindable var engine = engine
                Picker("Sort chats", selection: $engine.settings.display.sort) {
                    Text("By last updated").tag(ChatSort.updated)
                    Text("By date created").tag(ChatSort.created)
                }
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 36)
        }
    }

    private func chip(_ name: String, _ symbol: String?, _ isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.caption) }
                Text(name).lineLimit(1)
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(isSelected ? theme.bubble : theme.card, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var ownFolders: [Folder] { engine.folders.filter { $0.assistantID == engine.settings.assistantID } }

    // MARK: Chats

    private struct Day: Identifiable {
        let id: String
        var chats: [ChatSummary]
    }

    private var days: [Day] {
        let sort = engine.settings.display.sort
        let date = { (chat: ChatSummary) in sort == .updated ? chat.updatedAt : chat.createdAt }
        let chats = engine.chats.filter { $0.assistantID == engine.settings.assistantID && $0.folderID == app.folder }.sorted { date($0) > date($1) }
        var days: [Day] = []
        let pinned = chats.filter(\.isPinned)
        if !pinned.isEmpty { days.append(Day(id: "Pinned Chats", chats: pinned)) }
        for chat in chats where !chat.isPinned {
            let title = date(chat).dayTitle
            if days.last?.id == title { days[days.count - 1].chats.append(chat) } else { days.append(Day(id: title, chats: [chat])) }
        }
        return days
    }

    private var list: some View {
        let days = days
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if days.isEmpty {
                        Text("No conversations").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
                    }
                    ForEach(days) { day in
                        HStack(spacing: 6) {
                            if day.id == "Pinned Chats" { Image(systemName: "pin") }
                            Text(day.id)
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                        ForEach(day.chats) { row($0).id($0.id) }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .onAppear { reader.scrollTo(app.session.id) }
        }
    }

    private func row(_ chat: ChatSummary) -> some View {
        Button { Task { await app.open(chat.id) } } label: {
            HStack(spacing: 8) {
                Text(chat.title.nonBlank ?? "New message").lineLimit(1)
                Spacer(minLength: 0)
                if chat.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Pinned") }
                if engine.sessions[chat.id]?.isRunning == true { ProgressView().controlSize(.mini).accessibilityLabel("Generating") }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(chat.id == app.session.id ? AnyShapeStyle(theme.bubble) : AnyShapeStyle(.clear), in: .rect(cornerRadius: Corner.block))
            .contentShape(.rect(cornerRadius: Corner.block))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(chat.isPinned ? "Unpin the Chat" : "Pin the Chat", systemImage: chat.isPinned ? "pin.slash" : "pin") { withAnimation { engine.pin(chat.id, !chat.isPinned) } }
            Button("Regenerate title", systemImage: "arrow.clockwise") { Task { await engine.makeTitle(chat.id) } }
            Button("Move to Assistant", systemImage: "arrowshape.turn.up.right") {
                moving = chat
                movesToAssistant = true
            }
            Button("Move to Folder", systemImage: "folder") {
                moving = chat
                movesToFolder = true
            }
            Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { app.remove(chat.id) } }
        }
    }

    // MARK: Bottom

    private var bottom: some View {
        let assistant = engine.settings.assistant
        return VStack(spacing: 8) {
            if assistant.memory, engine.memory.status[assistant.memoryID]?.isRunning == true {
                Button { app.path.append(.memory(assistant.id)) } label: {
                    HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Dreaming…").font(.footnote.weight(.medium)); Spacer() }
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 0) {
                Button { picksAssistant = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "face.smiling")
                        Text(assistant.title).font(.body.weight(.medium)).lineLimit(1)
                        Spacer()
                    }
                    .padding(.leading, 18)
                    .frame(height: 54)
                    .contentShape(.rect)
                }
                .accessibilityHint("Changes the assistant")
                Button { app.path.append(.assistant(assistant.id)) } label: { AvatarView(name: assistant.title, avatar: assistant.avatar, size: 34).padding(10) }
                    .accessibilityLabel("Settings of \(assistant.title)")
            }
            .buttonStyle(.plain)
            .background(theme.card, in: .capsule)
            HStack(spacing: 8) {
                action("Assistant Settings", "person.crop.circle", .assistants)
                action("Statistics", "chart.bar", .statistics)
                action("Settings", "gearshape", .settings)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 24)
    }

    private func action(_ title: String, _ symbol: String, _ route: Route) -> some View {
        Button { app.path.append(route) } label: {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(maxWidth: .infinity).frame(height: 46).background(theme.bubble, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

extension Date {
    /// Today, Yesterday, 3 March or 3 March 2025
    var dayTitle: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) { return "Today" }
        if calendar.isDateInYesterday(self) { return "Yesterday" }
        let isThisYear = calendar.isDate(self, equalTo: .now, toGranularity: .year)
        return formatted(isThisYear ? .dateTime.day().month(.wide) : .dateTime.day().month(.wide).year())
    }
}

private struct FolderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Engine.self) private var engine
    let chat: ChatSummary?

    var body: some View {
        NavigationStack {
            List {
                row("Remove from Folder", "folder.badge.minus", nil)
                ForEach(engine.folders.filter { $0.assistantID == chat?.assistantID }) { row($0.name, "folder", $0.id) }
            }
            .navigationTitle("Move to Folder")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func row(_ name: String, _ symbol: String, _ id: ID?) -> some View {
        Button {
            if let chat { engine.move(chat.id, toFolder: id) }
            dismiss()
        } label: {
            HStack {
                Label(name, systemImage: symbol)
                Spacer()
                if id != nil, id == chat?.folderID { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Chooses an assistant, with the tags as a filter
struct AssistantSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let title: String
    let selected: ID?
    let edits: Bool
    let onSelect: (ID) -> Void
    @State private var tags: Set<ID> = []

    var body: some View {
        NavigationStack {
            List {
                if !engine.settings.tags.isEmpty { Section { TagFilter(tags: $tags).listRowBackground(Color.clear).listRowInsets(EdgeInsets()) } }
                ForEach(engine.settings.assistants.filter { tags.isEmpty || !tags.isDisjoint(with: $0.tags) }) { assistant in
                    HStack {
                        Button {
                            dismiss()
                            onSelect(assistant.id)
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(name: assistant.title, avatar: assistant.avatar, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(assistant.title).font(.body.weight(.medium))
                                    if assistant.id == selected { Text("Current Assistant").font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer()
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        if edits {
                            Button("Edit", systemImage: "square.and.pencil") {
                                dismiss()
                                app.path.append(.assistant(assistant.id))
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                    }
                    .listRowBackground(assistant.id == selected ? theme.bubble : theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct TagFilter: View {
    @Environment(Engine.self) private var engine
    @Binding var tags: Set<ID>

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(engine.settings.tags) { tag in
                    let isOn = tags.contains(tag.id)
                    Button { withAnimation(.snappy) { if isOn { tags.remove(tag.id) } else { tags.insert(tag.id) } } } label: {
                        Chip(text: tag.name, symbol: isOn ? "checkmark" : nil, isSelected: isOn)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }
}
