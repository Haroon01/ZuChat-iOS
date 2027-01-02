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
    @State private var asksName = false
    @State private var titled: ChatSummary?
    @State private var asksTitle = false
    @State private var asksNickname = false
    @State private var text = ""
    @State private var query = ""
    @State private var searchesAll = false
    /// The chats that match the search, with the message that does unless it is the title. nil without a search.
    @State private var found: [ID: SearchResult?]?
    @State private var searched: [ChatSummary] = []
    @State private var isSelecting = false
    @State private var selected: Set<ID> = []
    @FocusState private var isSearching: Bool
    /// The sheet for a new assistant, and that it comes next, once the list of assistants is gone
    @State private var adds = false
    @State private var addsNext = false
    @State private var room = 800.0
    @State private var hidesReminder = false
    @Namespace private var glass
    private static let jelly = Animation.spring(duration: 0.48, bounce: 0.38)

    var body: some View {
        list
            // The chats fade away below the buttons, so that their titles are not read through the glass
            .overlay(alignment: .bottom) {
                LinearGradient(stops: [.init(color: theme.drawer.opacity(0), location: 0), .init(color: theme.drawer.opacity(0.85), location: 0.3), .init(color: theme.drawer, location: 0.45)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 124)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                DrawerBottom {
                    isSearching = false
                    picksAssistant = true
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.height } action: { room = $0 }
        .animation(.snappy, value: query.isBlank)
        .onChange(of: app.isDrawerOpen) {
            guard !app.isDrawerOpen else { return }
            if isSelecting { endSelection() }
            picksAssistant = false
        }
        .sheet(isPresented: $picksAssistant, onDismiss: { if addsNext { (adds, addsNext) = (true, false) } }) {
            let current = engine.settings.assistant.id
            AssistantsSheet(selected: current, room: room) { id in
                // A locked one is opened first, and the sheet goes behind the curtain
                app.lock.open(id) {
                    picksAssistant = false
                    if id != current { app.select(assistant: id) }
                }
            } onEdit: { id in
                app.lock.open(id) {
                    picksAssistant = false
                    app.path.append(.assistant(id))
                }
            } onAdd: {
                addsNext = true
                picksAssistant = false
            }
        }
        .sheet(isPresented: $adds) {
            AddAssistantSheet {
                engine.settings.assistants.append($0)
                app.select(assistant: $0.id)
            }
        }
        .textPrompt("Rename Chat", isPresented: $asksTitle, text: $text, placeholder: "Title") { if let titled, let title = $0.trimmed.nonBlank { engine.rename(titled.id, title) } }
        .textPrompt("Nickname", isPresented: $asksNickname, text: $text, placeholder: "Nickname") { engine.settings.display.nickname = $0.trimmed }
        .textPrompt(renamed == nil ? "New Folder" : "Rename Folder", isPresented: $asksName, text: $text, placeholder: "Folder name") { name in
            guard let name = name.trimmed.nonBlank else { return }
            if let renamed { engine.rename(renamed, name) } else { engine.addFolder(name) }
        }
        .glassPanel(isPresented: $movesToFolder) { FolderSheet(chat: moving) }
        .glassPanel(isPresented: $movesToAssistant) {
            AssistantSheet(title: "Move to Assistant", selected: moving?.assistantID) { id in
                guard let moving else { return }
                engine.move(moving.id, toAssistant: id)
                if moving.id == app.session.id { engine.settings.assistantID = id }
            }
        }
    }

    // MARK: Top

    private var top: some View {
        VStack(spacing: 10) {
            profile
            search
            if let undo = app.undo {
                HStack {
                    Text(undo == 1 ? "Chat deleted" : "\(undo) chats deleted").font(.subheadline.weight(.medium)).monospacedDigit()
                    Spacer()
                    Button("Undo") { app.undoRemoving() }.font(.subheadline.weight(.semibold)).buttonStyle(.glass)
                }
                .padding(.leading, 18)
                .padding(.trailing, 6)
                .frame(height: 46)
                .glassEffect(theme.glass, in: .capsule)
                .padding(.horizontal, 12)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            Group { if isSelecting { selection } else if query.isBlank { folders } else { scope } }.transition(.opacity)
        }
        .padding(.top, 6)
        .padding(.bottom, 6)
        // Chats and titles that scroll on under it are only a faint blur
        .background { Rectangle().fill(.ultraThinMaterial).overlay { theme.drawer.opacity(0.88) }.ignoresSafeArea(edges: .top) }
    }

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
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5...11: "Good morning"
        case 12...17: "Good afternoon"
        default: "Good evening"
        }
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $query)
                .focused($isSearching)
                .submitLabel(.search)
                .accessibilityIdentifier("search")
            if !query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 44)
                    .contentShape(.rect)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(height: 46)
        .contentShape(.capsule)
        .touchGlass()
        .onTapGesture { isSearching = true }
        .padding(.horizontal, 12)
        .task(id: Search(query: query, assistant: searchesAll ? nil : engine.settings.assistantID, chats: engine.chats.count, assistants: engine.settings.assistants.count)) { await find() }
    }

    private struct Search: Hashable {
        var query: String
        var assistant: ID?
        var chats: Int
        var assistants: Int
    }

    /// Filters the list by titles and by the text of all messages
    private func find() async {
        guard !query.isBlank else {
            found = nil
            return
        }
        // The next letter often follows at once
        try? await Task.sleep(for: .milliseconds(90))
        guard !Task.isCancelled else { return }
        // Those of private assistants are only found in their own list
        let store = engine.store, query = query, assistants = searchesAll ? engine.searchedAssistants : [engine.settings.assistantID]
        let (messages, chats) = await Task.detached {
            ((try? store.searchChats(query, assistants: assistants)) ?? [:], (try? store.chats().filter { assistants?.contains($0.assistantID) != false }) ?? [])
        }.value
        guard !Task.isCancelled else { return }
        let words = query.split(whereSeparator: \.isWhitespace)
        var new: [ID: SearchResult?] = messages.mapValues { $0 }
        for chat in chats where new[chat.id] == nil && words.allSatisfy({ chat.title.localizedStandardContains($0) }) {
            new.updateValue(nil, forKey: chat.id)
        }
        // At once: chats that are on their way out would lie across those that come in
        searched = chats
        found = new
    }

    /// Takes the place of the folders during a search, which looks in all of them
    private var scope: some View {
        Picker("Assistants", selection: $searchesAll) {
            Text("Current Assistant").tag(false)
            Text("All Assistants").tag(true)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
    }

    private var selection: some View {
        HStack(spacing: 4) {
            Button("Exit selection", systemImage: "xmark") { endSelection() }.frame(width: 44, height: 36)
            Text("\(selected.count) selected").font(.subheadline.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
            Spacer()
            Button("Select All", systemImage: "checkmark.circle") {
                let all = Set(days.flatMap(\.chats).map(\.id))
                withAnimation(.snappy) { selected = selected == all ? [] : all }
            }
            .frame(width: 44, height: 36)
            Button("Delete selected", systemImage: "trash") {
                app.remove(Array(selected))
                endSelection()
            }.foregroundStyle(.red).frame(width: 44, height: 36).disabled(selected.isEmpty)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    private func endSelection() {
        withAnimation(.snappy) {
            isSelecting = false
            selected = []
        }
    }

    private var folders: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    chip("Chat", nil, app.folder == nil) { withAnimation(Self.jelly) { app.folder = nil } }
                    ForEach(ownFolders) { folder in
                        chip(folder.name, "folder", app.folder == folder.id, id: folder.id) { withAnimation(Self.jelly) { app.folder = folder.id } }
                            .contextMenu {
                                Button("Rename", systemImage: "pencil") {
                                    renamed = folder
                                    text = folder.name
                                    asksName = true
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    // Its chats stay, without a folder
                                    if app.folder == folder.id { app.folder = nil }
                                    withAnimation(.snappy) { engine.deleteFolder(folder.id) }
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
                .frame(height: 44)
                }
            }
            .frame(height: 44)
            Menu("Sort chats", systemImage: "arrow.up.arrow.down") {
                @Bindable var engine = engine
                Picker("Sort chats", selection: $engine.settings.display.sort) {
                    Text("By last updated").tag(ChatSort.updated)
                    Text("By date created").tag(ChatSort.created)
                }
            }
            .labelStyle(.iconOnly)
            .font(.footnote.weight(.semibold))
            .glassButton(theme.glass, .circle)
            .padding(.trailing, 12)
        }
        // The chips are 34 high, with room around them for the glass under a finger
        .padding(.vertical, -5)
    }

    private func chip(_ name: String, _ symbol: String?, _ isSelected: Bool, id: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.caption) }
                Text(name).lineLimit(1)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(isSelected ? theme.onAccent : .primary)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .contentShape(.capsule)
            .touchGlass(isSelected ? theme.accent : nil)
            // The blue drop is one and the same, and runs over to the folder that is chosen
            .glassEffectID(isSelected ? "selected" : id ?? name, in: glass)
        }
        .buttonStyle(Bare())
        .contentShape(.contextMenuPreview, .capsule)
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
        // Other assistants' chats are only loaded for a search
        let chats = (found == nil ? engine.chats : searched.filter { !engine.removed.contains($0.id) }).filter { chat in
            if let found { found[chat.id] != nil } else { chat.assistantID == engine.settings.assistantID && chat.folderID == app.folder }
        }.sorted { date($0) > date($1) }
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
        let days = days, reminder = BackupCard.isDue(engine.settings.backupReminder)
        return ScrollViewReader { reader in
            List {
                if let problem = app.backups.problem {
                    BackupProblemCard(problem: problem)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 8, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else if reminder.0, !hidesReminder {
                    BackupCard(days: reminder.days) { withAnimation { hidesReminder = true } }
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 8, trailing: 12))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                if days.isEmpty {
                    Text(found == nil ? "No Chats" : "No results").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 40)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                // iOS keeps the title of a day below the folders for as long as its chats are there
                ForEach(days) { day in
                    Section {
                        ForEach(day.chats) { chat in
                            cell(chat, hasLine: hasLine(chat, in: day))
                        }
                    } header: { title(day) }
                    .listSectionSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListHeaderHeight, 0)
            // Before the top is added: the row of folders in it scrolls too, and would get this margin as well
            .contentMargins(.bottom, DrawerBottom.height + 12, for: .scrollContent)
            .safeAreaInset(edge: .top, spacing: 0) { top }
            // The blur of iOS leaves out the titles of the days, which would run across the profile and the search
            .scrollEdgeEffectHidden(true, for: .all)
            .scrollDismissesKeyboard(.immediately)
            .onAppear { reader.scrollTo(app.session.id) }
        }
    }

    /// No line beside a marked chat, nor after the last one of a day
    private func hasLine(_ chat: ChatSummary, in day: Day) -> Bool {
        guard !isMarked(chat), let index = day.chats.firstIndex(where: { $0.id == chat.id }), index + 1 < day.chats.count else { return false }
        return !isMarked(day.chats[index + 1])
    }

    private func cell(_ chat: ChatSummary, hasLine: Bool) -> some View {
        let marked = isMarked(chat)
        let color: Color = marked ? theme.fill : theme.drawer
        let line: Visibility = hasLine ? .visible : .hidden
        return row(chat, marked)
            .listRowInsets(EdgeInsets())
            .listRowBackground(color)
            .listRowSeparator(.hidden, edges: .top)
            .listRowSeparator(line, edges: .bottom)
            .alignmentGuide(.listRowSeparatorLeading) { (_: ViewDimensions) -> CGFloat in 20 }
    }

    private func title(_ day: Day) -> some View {
        HStack(spacing: 6) {
            if day.id == "Pinned Chats" { Image(systemName: "pin").font(.footnote.weight(.semibold)) }
            Text(day.id)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.primary)
        .textCase(nil)
        .padding(.horizontal, Self.side)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The chats disappear under it
        .background { LinearGradient(stops: [.init(color: theme.drawer, location: 0.75), .init(color: theme.drawer.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom) }
        .listRowInsets(EdgeInsets())
        .accessibilityAddTraits(.isHeader)
    }

    /// Where the text of the list begins
    private static let side = 20.0

    private func isMarked(_ chat: ChatSummary) -> Bool { isSelecting ? selected.contains(chat.id) : chat.id == app.session.id }

    private func pin(_ chat: ChatSummary) { withAnimation { engine.pin(chat.id, !chat.isPinned) } }

    private func row(_ chat: ChatSummary, _ isMarked: Bool) -> some View {
        let match = found?[chat.id] ?? nil
        return Button {
            if isSelecting {
                withAnimation(.snappy) { if selected.remove(chat.id) == nil { selected.insert(chat.id) } }
            } else { Task { await app.open(chat.id, at: match?.messageID) } }
        } label: {
            HStack(spacing: 8) {
                if isSelecting {
                    Image(systemName: isMarked ? "checkmark.circle.fill" : "circle").foregroundStyle(isMarked ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(chat.title.nonBlank ?? "New message").foregroundStyle(.primary).lineLimit(1)
                    if let match { Text(highlighted(match.snippet)).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                    if found != nil, searchesAll { Text(engine.settings.assistant(chat.assistantID).title).font(.caption2).foregroundStyle(.tertiary) }
                }
                Spacer(minLength: 0)
                if chat.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Pinned") }
                if engine.sessions[chat.id]?.isRunning == true {
                    ProgressView().controlSize(.mini).accessibilityLabel("Generating")
                } else if app.isUnread(chat.id) {
                    Circle().fill(theme.accent).frame(width: 9, height: 9).accessibilityElement().accessibilityLabel("New Reply")
                }
            }
            .padding(.horizontal, Self.side)
            .padding(.vertical, found == nil ? 0 : 9)
            .frame(minHeight: 46)
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityAddTraits(isMarked ? .isSelected : [])
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !isSelecting { Button(chat.isPinned ? "Unpin" : "Pin", systemImage: chat.isPinned ? "pin.slash.fill" : "pin.fill") {
                // The row closes first, or it would be seen twice on its way
                Task {
                    try? await Task.sleep(for: .milliseconds(320))
                    pin(chat)
                }
            }.tint(.orange) }
        }
        .contextMenu {
            Button(chat.isPinned ? "Unpin the Chat" : "Pin the Chat", systemImage: chat.isPinned ? "pin.slash" : "pin") { pin(chat) }
            Button("Rename", systemImage: "pencil") {
                titled = chat
                text = chat.title
                asksTitle = true
            }
            Button("Regenerate title", systemImage: "arrow.clockwise") { Task { await engine.makeTitle(chat.id) } }
            Button("Move to Assistant", systemImage: "person.2") {
                moving = chat
                movesToAssistant = true
            }
            Button("Move to Folder", systemImage: "folder") {
                moving = chat
                movesToFolder = true
            }
            Button("Select", systemImage: "checkmark.circle") {
                withAnimation(.snappy) {
                    isSelecting = true
                    selected = [chat.id]
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { app.remove([chat.id]) } }
        }
    }

    /// The index puts [ ] around what was found
    private func highlighted(_ snippet: String) -> AttributedString {
        var result = AttributedString(), rest = Substring(snippet.replacing("\n", with: " "))
        while let start = rest.firstIndex(of: "["), let end = rest[start...].firstIndex(of: "]") {
            result += AttributedString(rest[..<start])
            var match = AttributedString(rest[rest.index(after: start)..<end])
            match.font = .footnote.bold()
            match.foregroundColor = .primary
            result += match
            rest = rest[rest.index(after: end)...]
        }
        return result + AttributedString(rest)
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
    @Environment(\.closePanel) private var close
    @Environment(Engine.self) private var engine
    let chat: ChatSummary?

    var body: some View {
        VStack(spacing: 0) {
            PanelTitle("Move to Folder")
            PanelList {
                row("Remove from Folder", "folder.badge.minus", nil)
                ForEach(engine.folders.filter { $0.assistantID == chat?.assistantID }) { row($0.name, "folder", $0.id) }
            }
        }
    }

    private func row(_ name: String, _ symbol: String, _ id: ID?) -> some View {
        PanelRow(isSelected: id != nil && id == chat?.folderID) {
            close()
            if let chat { engine.move(chat.id, toFolder: id) }
        } label: { Label(name, systemImage: symbol) }
    }
}

/// Chooses an assistant, with the tags as a filter
struct AssistantSheet: View {
    @Environment(\.closePanel) private var close
    @Environment(Engine.self) private var engine
    let title: String
    let selected: ID?
    let onSelect: (ID) -> Void
    @State private var tags: Set<ID> = []

    var body: some View {
        VStack(spacing: 0) {
            PanelTitle(title)
            if !engine.settings.tags.isEmpty { TagFilter(tags: $tags).padding(.horizontal, 16).padding(.bottom, 8) }
            PanelList {
                ForEach(engine.settings.assistants.filter { tags.isEmpty || !tags.isDisjoint(with: $0.tags) }) { assistant in
                    PanelRow(isSelected: assistant.id == selected) {
                        close()
                        onSelect(assistant.id)
                    } label: {
                        HStack(spacing: 12) {
                            AssistantPicture(assistant: assistant, size: 36)
                            Text(assistant.title).font(.body.weight(.medium))
                        }
                    }
                }
            }
        }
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
