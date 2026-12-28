import PhotosUI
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
        .navigationTitle("Assistant Settings")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, prompt: "Search assistants")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add", systemImage: "plus") { adds = true } } }
        .sheet(isPresented: $adds) { AddAssistantSheet { engine.settings.assistants.append($0) } }
        .confirmation("Delete", isPresented: $asksDelete, message: "Are you sure you want to delete this assistant? Its chats and memories are deleted too. This action cannot be undone.") {
            guard let chosen else { return }
            let isOpen = app.session.chat.assistantID == chosen.id
            withAnimation { engine.deleteAssistant(chosen.id) }
            if isOpen {
                app.folder = nil
                app.session = engine.newChat()
            }
        }
        .alert("Clone", isPresented: $asksClone) {
            Button("Cancel", role: .cancel) {}
            Button("Clone") { clone(memories: false) }
            Button("Clone and copy memories") { clone(memories: true) }
        }
        .task(id: engine.settings.assistants.map(\.memoryID)) {
            let store = engine.store, banks = Set(engine.settings.assistants.map(\.memoryID))
            memories = await Task.detached { Dictionary(uniqueKeysWithValues: banks.map { ($0, (try? store.memories($0).count) ?? 0) }) }.value
        }
    }

    private func clone(memories: Bool) { if let chosen { withAnimation { engine.copyAssistant(chosen.id, memories: memories) } } }

    private func row(_ assistant: Assistant) -> some View {
        HStack(spacing: 14) {
            AvatarView(name: assistant.title, avatar: assistant.avatar, size: 46)
            VStack(alignment: .leading, spacing: 5) {
                Text(assistant.title).font(.body.weight(.medium)).lineLimit(1)
                if !assistant.systemPrompt.isBlank { Text(assistant.systemPrompt.trimmed).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                let names = engine.settings.tags.filter { assistant.tags.contains($0.id) }.map(\.name)
                if assistant.memory || !names.isEmpty {
                    FlowLayout(spacing: 5) {
                        if assistant.memory { Badge(text: "Memory: \(memories[assistant.memoryID] ?? 0)", color: .green) }
                        ForEach(names, id: \.self) { Badge(text: $0) }
                    }
                }
            }
            Spacer(minLength: 0)
            Menu("More options", systemImage: "ellipsis") { actions(assistant) }
                .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small).foregroundStyle(.secondary).frame(width: 36, height: 44)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func actions(_ assistant: Assistant) -> some View {
        if engine.settings.assistants.count > 1 {
            Button("Delete", systemImage: "trash", role: .destructive) {
                chosen = assistant
                asksDelete = true
            }
        }
        Button("Clone", systemImage: "plus.square.on.square") {
            chosen = assistant
            asksClone = true
        }
    }
}

private struct AddAssistantSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let onAdd: (Assistant) -> Void
    @State private var assistant = Assistant()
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

/// The pages of one assistant
struct AssistantPage: View {
    @Environment(Engine.self) private var engine
    let id: ID

    var body: some View {
        let assistant = engine.settings.assistant(id)
        Page(assistant.title, isInline: true) {
            VStack(spacing: 12) {
                AvatarEditor(name: assistant.title, avatar: engine.binding(assistant: id).avatar, size: 96, showsPencil: true)
                if let model = engine.settings.model(assistant.modelID ?? engine.settings.chatModelID) {
                    HStack(spacing: 6) { ModelIcon(name: model.slug, size: 16); Text(model.title) }
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.quaternary, in: .capsule)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            Section {
                NavigationLink(value: Route.basics(id)) { RowLabel("Basic Settings", "Configure name, avatar, model, and parameters", symbol: "gearshape") }
                NavigationLink(value: Route.prompts(id)) { RowLabel("Prompts", "Set system prompts, message templates, and regex rules", symbol: "text.quote") }
                NavigationLink(value: Route.memory(id)) { RowLabel("Memory", "Manage assistant memory and recent chat references", symbol: "brain") }
                NavigationLink(value: Route.tools(id)) { RowLabel("Local Tools", "Enable local tools like JavaScript engine", symbol: "wrench.and.screwdriver") }
            }
        }
    }
}

struct AssistantBasicsPage: View {
    @Environment(Engine.self) private var engine
    let id: ID
    @State private var picksTags = false

    var body: some View {
        let assistant = engine.binding(assistant: id), value = assistant.wrappedValue
        Page("Basic Settings") {
            AvatarEditor(name: value.title, avatar: assistant.avatar, size: 96, showsPencil: true)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            Section {
                FieldRow(title: "Assistant Name", prompt: "Default Assistant", text: assistant.name)
                Button { picksTags = true } label: {
                    HStack {
                        RowLabel("Tags")
                        Spacer()
                        let names = engine.settings.tags.filter { value.tags.contains($0.id) }.map(\.name)
                        Text(names.isEmpty ? "No binding" : names.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                SwitchRow("Use Assistant Avatar", "Use assistant avatar and name instead of model avatar and name in chats", isOn: assistant.usesOwnAvatar)
            }
            Section {
                RowLabel("Chat Model", "Set the default chat model for the assistant. If not set, the global default chat model will be used")
                ModelField(id: assistant.modelID, clears: true)
                ReasoningRow(level: assistant.reasoning)
                SwitchRow("Stream Output", "Whether to enable streaming output for messages", isOn: assistant.streams)
            }
            Section {
                let isEverywhere = engine.settings.display.privateKeyboard
                SwitchRow(
                    "Private Keyboard",
                    isEverywhere ? "Already on for the whole app in General settings"
                        : "Turns off autocorrect and suggestions for this assistant, which should keep the keyboard from learning what you type",
                    isOn: isEverywhere ? .constant(true) : assistant.privateKeyboard
                )
                .disabled(isEverywhere)
            }
            Section {
                optional("Temperature", "Usually 1. Not recommended to change for reasoning models.", assistant.temperature, 0...2, 0.05)
                optional("Top P", "Please don't modify this value unless you know what you're doing", assistant.topP, 0...1, 0.05)
            }
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    RowLabel("Context Message Limit", "Limits the number of recent messages sent to the model")
                    TextField("0", text: .number(Binding { value.contextLimit } set: { assistant.wrappedValue.contextLimit = $0 ?? 0 })).keyboardType(.numberPad)
                }
            } footer: {
                Text("Enter 0 for unlimited; otherwise 20 or more is recommended. Limiting context invalidates the prompt cache each time the context is trimmed. A larger limit trims less often; unlimited never trims and keeps the cache fully intact.")
            }
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    RowLabel("Max Tokens", "Maximum number of tokens to generate. Leave empty for no limit.")
                    TextField("No limit", text: .number(Binding { value.maxTokens } set: { assistant.wrappedValue.maxTokens = $0 == 0 ? nil : $0 })).keyboardType(.numberPad)
                }
            }
            Section {
                SwitchRow("Gradient Background", "Use a dynamic gradient background on the chat page", isOn: assistant.gradient)
                BackgroundPicker(background: assistant.background)
                if value.background != nil {
                    SliderRow(title: "Background Opacity", detail: "Adjust chat background image visibility", value: assistant.backgroundOpacity, range: 0...1, step: 0.05)
                }
            }
        }
        .sheet(isPresented: $picksTags) { TagSheet(tags: assistant.tags) }
    }

    private func optional(_ title: String, _ detail: String, _ value: Binding<Double?>, _ range: ClosedRange<Double>, _ step: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SwitchRow(title, detail, isOn: Binding { value.wrappedValue != nil } set: { on in withAnimation { value.wrappedValue = on ? 1 : nil } })
            if let number = value.wrappedValue {
                HStack {
                    Slider(value: Binding { value.wrappedValue ?? 1 } set: { value.wrappedValue = ($0 * 100).rounded() / 100 }, in: range, step: step) { Text(title) }
                    Text(number.formatted(.number.precision(.fractionLength(2)))).font(.subheadline.monospacedDigit()).frame(width: 44, alignment: .trailing)
                }
            }
        }
    }
}

private struct TagSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Engine.self) private var engine
    @Binding var tags: [ID]
    @State private var name = ""

    var body: some View {
        @Bindable var engine = engine
        NavigationStack {
            List {
                HStack {
                    TextField("New tag", text: $name).onSubmit(add)
                    Button("Add", systemImage: "plus.circle.fill", action: add).labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small).disabled(name.isBlank)
                }
                ForEach($engine.settings.tags) { $tag in
                    HStack {
                        TextField("Tag", text: $tag.name)
                        Toggle(tag.name, isOn: Binding { tags.contains(tag.id) } set: { on in
                            tags.removeAll { $0 == tag.id }
                            if on { tags.append(tag.id) }
                        })
                        .labelsHidden()
                    }
                }
                .onDelete { offsets in
                    let removed = Set(offsets.map { engine.settings.tags[$0].id })
                    engine.settings.tags.remove(atOffsets: offsets)
                    engine.settings.assistants = engine.settings.assistants.map { assistant in
                        var assistant = assistant
                        if !removed.isDisjoint(with: assistant.tags) { assistant.tags.removeAll(where: removed.contains) }
                        return assistant
                    }
                }
            }
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }
        .scrollContentBackground(.hidden)
        .presentationDetents([.medium, .large])
    }

    private func add() {
        guard let name = name.trimmed.nonBlank else { return }
        let tag = Tag(name: name)
        engine.settings.tags.append(tag)
        tags.append(tag.id)
        self.name = ""
    }
}

private struct BackgroundPicker: View {
    @Environment(Engine.self) private var engine
    @Binding var background: String?
    @State private var picks = false
    @State private var photo: PhotosPickerItem?
    @State private var asksURL = false
    @State private var url = ""

    var body: some View {
        HStack {
            RowLabel("Chat Background", "Set background image for assistant chat page")
            Spacer()
            Menu {
                Button("Select from Gallery", systemImage: "photo") { picks = true }
                Button("Enter Image URL", systemImage: "link") { url = ""; asksURL = true }
                if background != nil { Button("Remove Background", systemImage: "trash", role: .destructive) { replace(nil) } }
            } label: {
                if let background {
                    RemotePicture(url: background, side: 56) { Color.gray.opacity(0.3) }.frame(width: 44, height: 56).clipShape(.rect(cornerRadius: 12))
                } else { Image(systemName: "photo.badge.plus").font(.title3) }
            }
            .accessibilityLabel(background == nil ? "Select Background Image" : "Change Background Image")
        }
        .photosPicker(isPresented: $picks, selection: $photo, matching: .images)
        .onChange(of: photo) {
            guard let item = photo else { return }
            photo = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let file = try? engine.store.files.save(data, extension: item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg") else { return }
                replace(file)
            }
        }
        .textPrompt("Enter Image URL", isPresented: $asksURL, text: $url, placeholder: "https://") { if let url = $0.trimmed.nonBlank { replace(url) } }
    }

    private func replace(_ new: String?) {
        if let background, engine.settings.assistants.count(where: { $0.background == background }) == 1 { engine.store.files.delete(background) }
        background = new
    }
}

struct AssistantToolsPage: View {
    @Environment(Engine.self) private var engine
    let id: ID

    private static let tools: [(LocalTool, String, String, String)] = [
        (.javascript, "JavaScript Engine", "Execute JavaScript code for calculations and scripting", "curlybraces"),
        (.time, "Time Info", "Get current date, weekday, time, and timezone info from the device", "clock"),
        (.clipboard, "Clipboard", "Read or write plain text from the device clipboard", "clipboard"),
        (.askUser, "Ask User", "Allow the AI to ask you questions for clarification", "questionmark.bubble"),
        (.calendar, "Calendar", "Let the AI query and create calendar events", "calendar"),
        (.chart, "Chart Display", "Let the AI display line, bar, and scatter charts", "chart.xyaxis.line"),
    ]

    var body: some View {
        let assistant = engine.binding(assistant: id)
        Page("Local Tools") {
            Section {
                ForEach(Self.tools, id: \.0) { tool, title, detail, symbol in
                    SwitchRow(title, detail, symbol: symbol, isOn: Binding { assistant.wrappedValue.localTools.contains(tool) } set: { on in
                        assistant.wrappedValue.localTools.removeAll { $0 == tool }
                        if on { assistant.wrappedValue.localTools.append(tool) }
                        if on, tool == .calendar { Task { _ = await Calendars.allowed() } }
                    })
                }
            }
        }
    }
}
