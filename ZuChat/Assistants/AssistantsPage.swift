import SwiftUI
import UniformTypeIdentifiers
import ZuChatCore

struct AssistantsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var tags: Set<ID> = []
    @State private var memories: [ID: Int] = [:]
    @State private var adds = false
    @State private var chosen: Assistant?
    @State private var asksDelete = false
    @State private var asksClone = false

    var body: some View {
        let shown = engine.settings.assistants.filter {
            (query.isBlank || $0.title.localizedCaseInsensitiveContains(query.trimmed)) && (tags.isEmpty || !tags.isDisjoint(with: $0.tags))
        }
        List {
            if !engine.settings.tags.isEmpty { Section { TagFilter(tags: $tags).listRowBackground(Color.clear).listRowInsets(EdgeInsets()) } }
            ForEach(shown) { assistant in
                NavigationLink(value: Route.assistant(assistant.id)) { row(assistant) }
                    .listRowBackground(theme.card)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 60 }
                    .contentShape(.contextMenuPreview, .rect(cornerRadius: Corner.block))
                    .contextMenu { actions(assistant) }
                    .swipeActions { actions(assistant) }
            }
            .onMove { from, to in if shown.count == engine.settings.assistants.count { engine.settings.assistants.move(fromOffsets: from, toOffset: to) } }
        }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Assistants")
        .navigationBarTitleDisplayMode(.large)
        // Not at the bottom, where iOS puts it: from there it stayed behind on the pages after this one, as an empty piece of glass
        .searchable(text: $query, placement: .navigationBarDrawer, prompt: "Search assistants")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add", systemImage: "plus") { adds = true } } }
        .sheet(isPresented: $adds) { AddAssistantSheet { engine.settings.assistants.append($0) } }
        .confirmation("Delete “\(chosen?.title ?? "")”?", isPresented: $asksDelete, message: "Its chats and memories are deleted too. This cannot be undone.") {
            guard let chosen else { return }
            let isOpen = app.session.chat.assistantID == chosen.id
            withAnimation { engine.deleteAssistant(chosen.id) }
            if isOpen {
                app.folder = nil
                app.session = engine.newChat()
            }
        }
        .alert("Duplicate “\(chosen?.title ?? "")”?", isPresented: $asksClone) {
            Button("Cancel", role: .cancel) {}
            Button("Without Memories") { clone(memories: false) }
            Button("With Memories") { clone(memories: true) }
        }
        .task(id: engine.settings.assistants.map(\.memoryID)) {
            let store = engine.store, banks = Set(engine.settings.assistants.map(\.memoryID))
            memories = await Task.detached { Dictionary(uniqueKeysWithValues: banks.map { ($0, (try? store.memories($0).count) ?? 0) }) }.value
        }
    }

    private func clone(memories: Bool) { if let chosen { withAnimation { engine.copyAssistant(chosen.id, memories: memories) } } }

    private func row(_ assistant: Assistant) -> some View {
        let isLocked = app.lock.isLocked(assistant.id)
        return HStack(spacing: 14) {
            AssistantPicture(assistant: assistant, size: 46)
            VStack(alignment: .leading, spacing: 5) {
                Text(assistant.title).font(.body.weight(.medium)).lineLimit(1)
                if !isLocked, let summary = assistant.summary { Text(summary).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                let names = engine.settings.tags.filter { assistant.tags.contains($0.id) }.map(\.name)
                if assistant.memory && !isLocked || !names.isEmpty {
                    FlowLayout(spacing: 5) {
                        if assistant.memory, !isLocked { Badge(text: "Memory: \(memories[assistant.memoryID] ?? 0)", color: .green) }
                        ForEach(names, id: \.self) { Badge(text: $0) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func actions(_ assistant: Assistant) -> some View {
        if engine.settings.assistants.count > 1 {
            Button("Delete", systemImage: "trash", role: .destructive) {
                app.lock.open(assistant.id) {
                    chosen = assistant
                    asksDelete = true
                }
            }
        }
        Button("Duplicate", systemImage: "plus.square.on.square") {
            chosen = assistant
            asksClone = true
        }
    }
}

struct AddAssistantSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let onAdd: (Assistant) -> Void
    @State private var assistant = Assistant.new()
    @State private var isAdvanced = false
    @State private var imports = false
    @State private var error: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    Spacer()
                    AvatarEditor(name: assistant.name, avatar: $assistant.avatar, size: 80, showsPencil: true)
                    Spacer()
                }
                .listRowBackground(Color.clear)
                Section { TextField("Assistant Name", text: $assistant.name).focused($isFocused) }
                InstructionFields(assistant: $assistant, isAdvanced: $isAdvanced)
                Section {
                    Button("Import Tavern Character Card", systemImage: "person.text.rectangle") { imports = true }
                } footer: { Text(error ?? "A PNG or JSON file").foregroundStyle(error == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red)) }
            }
            .navigationTitle("Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark") { finish(assistant) }.disabled(assistant.name.isBlank) }
            }
            .fileImporter(isPresented: $imports, allowedContentTypes: [.png, .json]) { result in
                guard let url = try? result.get() else { return }
                let isOpen = url.startAccessingSecurityScopedResource()
                defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    var card = try Assistant(characterCard: data)
                    if Assistant.isPNG(data) { card.background = try engine.store.files.save(data, extension: "png") }
                    finish(card)
                } catch { self.error = error.localizedDescription }
            }
            .onAppear { isFocused = true }
        }
        .scrollContentBackground(.hidden)
        .presentationDetents([.medium, .large])
    }

    private func finish(_ assistant: Assistant) {
        dismiss()
        onAdd(assistant)
    }
}
