import SwiftUI
import ZuChatCore

struct ProvidersPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var adds = false
    @State private var deleted: Provider?
    @State private var asksDelete = false

    var body: some View {
        List {
            ForEach(engine.settings.providers.filter { query.isBlank || $0.name.localizedCaseInsensitiveContains(query.trimmed) }) { provider in
                NavigationLink(value: Route.provider(provider.id)) {
                    HStack(spacing: 14) {
                        ModelIcon(name: provider.name, size: 34)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(provider.name).font(.body.weight(.medium))
                            HStack(spacing: 6) {
                                Badge(text: provider.enabled ? "Enabled" : "Disabled", color: provider.enabled ? .green : .orange)
                                Badge(text: "\(provider.models.count) models")
                                QuotaText(provider: provider)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 48 }
                    .opacity(provider.enabled ? 1 : 0.6)
                }
                .listRowBackground(theme.card)
                .contentShape(.contextMenuPreview, .rect(cornerRadius: Corner.block))
                .contextMenu { delete(provider) }
                .swipeActions { delete(provider) }
            }
            .onMove { from, to in if query.isBlank { engine.settings.providers.move(fromOffsets: from, toOffset: to) } }
        }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Providers")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query, prompt: "Search providers")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add", systemImage: "plus") { adds = true } } }
        .sheet(isPresented: $adds) {
            AddProviderSheet {
                engine.settings.providers.insert($0, at: 0)
                app.path.append(.provider($0.id))
            }
        }
        .confirmation("Confirm Delete", isPresented: $asksDelete, message: "Are you sure you want to delete this provider? This action cannot be undone.") {
            if let deleted { withAnimation { engine.settings.providers.removeAll { $0.id == deleted.id } } }
        }
    }

    /// The built-in ones come back at the next start, so they can only be turned off
    @ViewBuilder private func delete(_ provider: Provider) -> some View {
        if provider.isBuiltIn {
            Button(provider.enabled ? "Disable" : "Enable", systemImage: "power") {
                var provider = provider
                provider.enabled.toggle()
                engine.settings.update(provider)
            }
        } else {
            Button("Delete", systemImage: "trash", role: .destructive) {
                deleted = provider
                asksDelete = true
            }
        }
    }
}

extension Provider {
    var isBuiltIn: Bool { Self.builtIn.contains { $0.id == id } }
}

private struct AddProviderSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (Provider) -> Void
    @State private var provider = Provider(.openai, name: "OpenAI")

    var body: some View {
        NavigationStack {
            Form {
                KindPicker(provider: $provider)
                ConnectionFields(provider: $provider)
            }
            .navigationTitle("Add Provider")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", systemImage: "checkmark") {
                        dismiss()
                        onAdd(provider)
                    }
                    .disabled(provider.name.isBlank)
                }
            }
        }
    }
}

private struct KindPicker: View {
    @Binding var provider: Provider

    var body: some View {
        Picker("Type", selection: Binding { provider.kind } set: { kind in
            // A changed address or name is kept
            if provider.baseURL == provider.kind.defaultURL { provider.baseURL = kind.defaultURL }
            if provider.name == provider.kind.title { provider.name = kind.title }
            provider.kind = kind
        }) {
            ForEach([Provider.Kind.openai, .google, .claude], id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}

/// Name, key and address, with the options of each kind
private struct ConnectionFields: View {
    @Binding var provider: Provider
    @State private var showsKey = false

    var body: some View {
        Section {
            SwitchRow("Enable", isOn: $provider.enabled)
            FieldRow(title: "Name", text: $provider.name)
            VStack(alignment: .leading, spacing: 6) {
                Text("API Key").font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Group {
                        if showsKey { TextField("", text: $provider.apiKey, axis: .vertical) } else { SecureField("", text: $provider.apiKey) }
                    }
                    .accessibilityLabel("API Key")
                    .plainInput()
                    Button(showsKey ? "Hide" : "Show", systemImage: showsKey ? "eye.slash" : "eye") { showsKey.toggle() }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                }
            }
            .padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    FieldRow(title: "API Base Url", text: $provider.baseURL).plainInput()
                    if provider.baseURL != provider.kind.defaultURL, !provider.isBuiltIn {
                        Button("Reset to default", systemImage: "arrow.uturn.backward") { provider.baseURL = provider.kind.defaultURL }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                    }
                }
                if URL(string: provider.baseURL)?.host() == nil { Text("Invalid address").font(.caption).foregroundStyle(.red) }
            }
            switch provider.kind {
            case .openai:
                if provider.usesResponses {
                    FieldRow(title: "API Path", text: $provider.responsesPath).plainInput()
                } else {
                    FieldRow(title: "API Path", text: $provider.chatPath).plainInput()
                }
                SwitchRow(
                    "Response API", "OpenAI's next-generation API. Most providers do not support it. If you don't know what this is, don't enable it.", isOn: $provider.usesResponses
                )
                if !provider.usesResponses { SwitchRow("Include History Reasoning", isOn: $provider.sendsPastReasoning) }
            case .claude:
                SwitchRow("Prompt caching (cache_control)", isOn: $provider.promptCaching)
                if provider.promptCaching {
                    Picker("Prompt cache TTL", selection: $provider.cacheOneHour) {
                        Text("5 minutes").tag(false)
                        Text("1 hour").tag(true)
                    }
                }
            case .google: SwitchRow("Vertex AI", isOn: $provider.vertex)
            case .account: EmptyView()
            }
        }
    }
}

extension View {
    /// For keys, addresses and names of models
    func plainInput() -> some View { autocorrectionDisabled().textInputAutocapitalization(.never) }
}

struct ProviderPage: View {
    private enum Tab { case configuration, models }
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let id: ID
    @State private var tab = Tab.configuration
    @State private var draft: Provider?
    @State private var tests = false
    @State private var asksDelete = false
    @State private var picksModels = false
    @State private var editedModel: Model?
    @State private var deletedModel: Model?
    @State private var asksDeleteModel = false

    var body: some View {
        let saved = engine.settings.providers.first { $0.id == id }
        Page(saved?.name ?? "Provider", isInline: true) {
            Picker("Page", selection: $tab.animation()) {
                Text("Configuration").tag(Tab.configuration)
                Text("Models").tag(Tab.models)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if let saved {
                let provider = Binding { draft ?? saved } set: { draft = $0 }
                switch tab {
                case .configuration:
                    if saved.kind == .account {
                        Text("Signing in with an account is not part of this app. Add an API key provider instead.").foregroundStyle(.secondary)
                    } else {
                        if !saved.isBuiltIn { KindPicker(provider: provider) }
                        ConnectionFields(provider: provider)
                        QuotaFields(provider: provider)
                        Section {
                            Button("Test Connection", systemImage: "bolt.horizontal") { tests = true }
                            if !saved.isBuiltIn { Button("Delete", systemImage: "trash", role: .destructive) { asksDelete = true } }
                        }
                    }
                case .models:
                    ProviderModels(id: id, picks: $picksModels, edited: $editedModel) {
                        deletedModel = $0
                        asksDeleteModel = true
                    }
                }
            }
        }
        .toolbar {
            if let draft, draft != saved, tab == .configuration {
                ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark", action: save).disabled(draft.name.isBlank || URL(string: draft.baseURL)?.host() == nil) }
            }
        }
        // Leaving keeps what was typed
        .onDisappear { if draft?.name.isBlank == false { save(quietly: true) } }
        .sheet(isPresented: $tests) { if let provider = draft ?? saved { TestSheet(provider: provider) } }
        .confirmation("Confirm Delete", isPresented: $asksDelete, message: "Are you sure you want to delete this provider? This action cannot be undone.") {
            draft = nil
            // The page may have been opened from the chat, without another one below it
            if !app.path.isEmpty { app.path.removeLast() }
            engine.settings.providers.removeAll { $0.id == id }
        }
        // On the page, as a section would give these to each of its rows
        .sheet(isPresented: $picksModels) { AvailableModels(provider: engine.binding(provider: id)) }
        .sheet(item: $editedModel) { model in
            ModelEditor(model: model, isNew: saved?.models.contains { $0.id == model.id } != true, supportsTools: saved?.kind != .account) { new in
                guard var provider = engine.settings.providers.first(where: { $0.id == id }) else { return }
                if let index = provider.models.firstIndex(where: { $0.id == new.id }) { provider.models[index] = new } else { provider.models.append(new) }
                engine.settings.update(provider)
            }
        }
        .confirmation("Confirm Delete", isPresented: $asksDeleteModel, message: "Are you sure you want to delete \"\(deletedModel?.title ?? "")\"? This action cannot be undone.") {
            withAnimation { engine.binding(provider: id).wrappedValue.models.removeAll { $0.id == deletedModel?.id } }
        }
    }

    private func save() { save(quietly: false) }

    private func save(quietly: Bool) {
        guard var draft, let current = engine.settings.providers.first(where: { $0.id == id }) else { return }
        // Models are saved as they change
        draft.models = current.models
        draft.name = draft.name.trimmed
        draft.apiKey = draft.apiKey.trimmed
        draft.baseURL = draft.baseURL.trimmed.replacing(/\/+$/, with: "")
        self.draft = nil
        guard draft != current else { return }
        engine.settings.update(draft)
        if !quietly { app.say("Save successful") }
    }
}

/// How the balance is asked for
private struct QuotaFields: View {
    @Binding var provider: Provider
    @State private var showsMore = false

    var body: some View {
        Section {
            SwitchRow("Get account balance", isOn: $provider.quota.enabled)
            if provider.quota.enabled {
                DisclosureGroup("Request", isExpanded: $showsMore) {
                    Picker("Method", selection: $provider.quota.method) { ForEach(["GET", "POST"], id: \.self) { Text($0) } }
                    FieldRow(title: "URL", axis: .vertical, text: $provider.quota.url).plainInput()
                    FieldRow(title: "Result Json Key", axis: .vertical, text: $provider.quota.resultPath).plainInput()
                    if provider.quota.method == "POST" { FieldRow(title: "Body", axis: .vertical, text: $provider.quota.body).plainInput() }
                    let headers = provider.quota.headers ?? []
                    ForEach(headers.indices, id: \.self) { index in
                        HStack {
                            TextField("Header Name", text: header(index, \.name))
                            TextField("Header Value", text: header(index, \.value))
                            Button("Delete Header", systemImage: "minus.circle.fill", role: .destructive) { provider.quota.headers?.remove(at: index) }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                        }
                        .plainInput()
                    }
                    Button("Add Header", systemImage: "plus") { provider.quota.headers = headers + [Header("", "")] }
                }
            }
        } footer: {
            if provider.quota.enabled { Text("Variables: {{baseUrl}}, {{apiKey}}. The API key is sent to this URL with the headers above; without headers of your own, the usual ones are sent.") }
        }
    }

    private func header(_ index: Int, _ field: WritableKeyPath<Header, String>) -> Binding<String> {
        Binding {
            let headers = provider.quota.headers ?? []
            return headers.indices.contains(index) ? headers[index][keyPath: field] : ""
        } set: { if provider.quota.headers?.indices.contains(index) == true { provider.quota.headers?[index][keyPath: field] = $0 } }
    }
}

private struct TestSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Engine.self) private var engine
    let provider: Provider
    @State private var modelID: ID?
    @State private var results: [Client.Check: Result<String, any Error>] = [:]
    @State private var running: Set<Client.Check> = []

    var body: some View {
        let models = provider.models.filter { $0.type == .chat }
        NavigationStack {
            Form {
                Section {
                    if models.isEmpty { Text("Add a model first").foregroundStyle(.secondary) } else {
                        Picker("Model", selection: $modelID) { ForEach(models) { Text($0.title).tag(ID?.some($0.id)) } }.pickerStyle(.navigationLink)
                    }
                }
                Section {
                    row("Non-streaming", .whole)
                    row("Streaming", .streaming)
                    row("Tool Call", .tool)
                }
                Button("Test") { for check in Client.Check.allCases { run(check) } }.disabled(modelID == nil || !running.isEmpty)
            }
            .navigationTitle("Test Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
            .onAppear { if modelID == nil { modelID = models.first?.id } }
        }
        .scrollContentBackground(.hidden)
        .presentationDetents([.medium, .large])
    }

    private func row(_ title: String, _ check: Client.Check) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                if running.contains(check) { ProgressView() } else {
                    switch results[check] {
                    case .success: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Works")
                    case .failure: Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityLabel("Failed")
                    case nil: EmptyView()
                    }
                }
            }
            switch results[check] {
            case .success(let text): Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(6)
            case .failure(let error): Text(error.localizedDescription).font(.footnote).foregroundStyle(.red).textSelection(.enabled)
            case nil: EmptyView()
            }
        }
    }

    private func run(_ check: Client.Check) {
        guard let model = provider.models.first(where: { $0.id == modelID }) else { return }
        running.insert(check)
        results[check] = nil
        let client = Client(provider, transport: engine.transport)
        Task {
            do { results[check] = .success(try await client.test(model, check)) } catch { results[check] = .failure(error) }
            running.remove(check)
        }
    }
}

// MARK: - Models

private struct ProviderModels: View {
    @Environment(Engine.self) private var engine
    let id: ID
    @Binding var picks: Bool
    @Binding var edited: Model?
    let onDelete: (Model) -> Void

    var body: some View {
        let provider = engine.binding(provider: id)
        Section {
            Button("Available Models", systemImage: "shippingbox") { picks = true }
            Button("Add New Model", systemImage: "plus") { edited = Model(slug: "") }
        }
        Section {
            if provider.wrappedValue.models.isEmpty {
                VStack(spacing: 4) { Text("No models"); Text("Use the buttons above to add models").font(.footnote) }
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 20)
            }
            ForEach(provider.wrappedValue.models) { model in
                Button { edited = model } label: { ModelLabel(model: model).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Delete", systemImage: "trash") { onDelete(model) }.tint(.red)
                    }
            }
            .onMove { provider.wrappedValue.models.move(fromOffsets: $0, toOffset: $1) }
        } footer: { if !provider.wrappedValue.models.isEmpty { Text("Tap to edit, swipe to delete, hold and drag to reorder.") } }
    }
}

/// What the provider offers, to tick off
private struct AvailableModels: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Engine.self) private var engine
    @Binding var provider: Provider
    @State private var models: [Model]?
    @State private var error: String?
    @State private var query = ""

    var body: some View {
        let shown = (models ?? []).matching(query)
        let have = Set(provider.models.map(\.slug))
        let hasAll = !shown.isEmpty && shown.allSatisfy { have.contains($0.slug) }
        NavigationStack {
            List {
                if !shown.isEmpty {
                    Button(hasAll ? "Deselect All" : "Select All (\(shown.count))", systemImage: hasAll ? "minus.circle" : "checklist") {
                        if hasAll {
                            let slugs = Set(shown.map(\.slug))
                            provider.models.removeAll { slugs.contains($0.slug) }
                        } else { provider.models += shown.filter { !have.contains($0.slug) } }
                    }
                }
                ForEach(shown, id: \.slug) { model in
                    let isAdded = have.contains(model.slug)
                    Button {
                        if isAdded { provider.models.removeAll { $0.slug == model.slug } } else { provider.models.append(model) }
                    } label: {
                        HStack {
                            ModelLabel(model: model)
                            Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle").font(.title3).foregroundStyle(isAdded ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isAdded ? .isSelected : [])
                }
            }
            .overlay {
                if let error { ContentUnavailableView("Could not load the models", systemImage: "wifi.exclamationmark", description: Text(error)) } else if models == nil { ProgressView() }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Enter model name to filter")
            .autocorrectionDisabled()
            .navigationTitle("Available Models")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Refresh", systemImage: "arrow.clockwise") { Task { await load() } } }
            }
        }
        .task { await load() }
    }

    private func load() async {
        models = nil
        error = nil
        do { models = try await Client(provider, transport: engine.transport).models().sorted { $0.slug.localizedStandardCompare($1.slug) == .orderedAscending } } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct ModelEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var model: Model
    let isNew: Bool
    let supportsTools: Bool
    let onSave: (Model) -> Void

    private static let lengths = [128_000, 200_000, 1_000_000]

    var body: some View {
        NavigationStack {
            Form {
                Section("Basic Settings") {
                    FieldRow(title: "Model ID", prompt: "e.g.: openai/gpt-5", text: $model.slug)
                        .plainInput()
                        .onSubmit { if isNew { model = ModelCatalogue.shared.describe(model) } }
                    FieldRow(title: "Model Display Name", prompt: "For UI display", text: $model.name)
                    Picker("Model Type", selection: $model.type) {
                        Text("Chat").tag(ModelType.chat)
                        Text("Embedding").tag(ModelType.embedding)
                    }
                    .pickerStyle(.segmented)
                }
                if model.type == .chat {
                    Section("Input Modality") { toggle("Text", .text, $model.input); toggle("Image", .image, $model.input) }
                    Section("Output Modality") { toggle("Text", .text, $model.output); toggle("Image", .image, $model.output) }
                    Section("Abilities") { toggle("Tool", .tool, $model.abilities); toggle("Reasoning", .reasoning, $model.abilities) }
                    Section("Context Length") {
                        HStack {
                            ForEach(Self.lengths, id: \.self) { length in
                                Button { model.contextLength = length } label: { Chip(text: length.short, isSelected: model.contextLength == length) }.buttonStyle(.plain)
                            }
                        }
                        TextField("Custom", text: .number(Binding { model.contextLength > 0 ? model.contextLength : nil } set: { model.contextLength = $0 ?? 0 })).keyboardType(.numberPad)
                    }
                    if supportsTools {
                        Section {
                            toggle("Search", .search, $model.tools)
                            toggle("URL Context", .urlContext, $model.tools)
                            toggle("Image Generation", .imageGeneration, $model.tools)
                        } header: { Text("Built-in Tools") } footer: { Text("These tools are provided by the API itself, for example by Gemini. Not every provider supports them.") }
                    }
                }
            }
            .navigationTitle(isNew ? "Add New Model" : "Edit Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Confirm", systemImage: "checkmark") {
                        model.slug = model.slug.trimmed
                        onSave(model)
                        dismiss()
                    }
                    .disabled(model.slug.isBlank)
                }
            }
        }
    }

    private func toggle<T: Equatable>(_ title: String, _ value: T, _ list: Binding<[T]>) -> some View {
        Toggle(title, isOn: Binding { list.wrappedValue.contains(value) } set: { on in
            list.wrappedValue.removeAll { $0 == value }
            if on { list.wrappedValue.append(value) }
        })
    }
}
