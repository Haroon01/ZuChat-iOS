import SwiftUI
import ZuChatCore

/// The models for each job, and the prompt for titles
struct ModelsPage: View {
    @Environment(Engine.self) private var engine
    @State private var showsPrompts = false

    var body: some View {
        @Bindable var engine = engine
        Page("Default Models") {
            Picker("Page", selection: $showsPrompts.animation()) {
                Text("Model").tag(false)
                Text("Prompts").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if showsPrompts {
                Section {
                    TextField("Prompt", text: $engine.settings.titlePrompt, axis: .vertical).font(.callout).lineLimit(5...30)
                    Button("Reset") { engine.settings.titlePrompt = Prompts.title }.disabled(engine.settings.titlePrompt == Prompts.title)
                } header: { Text("Title Generation") } footer: { Text("Variables: Conversation content: {content}, Language: {locale}") }
            } else {
                Section {
                    RowLabel("Chat Model", "Global default chat model", symbol: "bubble.left")
                    ModelField(id: Binding { engine.settings.chatModelID } set: { engine.settings.chatModelID = $0 ?? "" })
                }
                Section {
                    RowLabel("Fast Model", "Model used for titles, compression and other fast or background tasks", symbol: "bolt")
                    ModelField(id: Binding { engine.settings.fastModelID } set: { engine.settings.fastModelID = $0 ?? "" })
                    ReasoningRow(level: $engine.settings.fastReasoning)
                    SwitchRow("Name Chats Automatically", isOn: $engine.settings.autoTitle)
                }
                Section {
                    RowLabel("Memory Consolidation Model", "Model used to organise conversations into long-term memory; uses the fast model when not set", symbol: "brain")
                    ModelField(id: $engine.settings.memoryModelID, placeholder: "Same as fast model", clears: true)
                    ReasoningRow(level: $engine.settings.memoryReasoning)
                }
                OfferSection()
            }
        }
    }
}

/// The list of OpenRouter, which the app looks at once a day
private struct OfferSection: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine

    var body: some View {
        let list = engine.models
        Section {
            LabeledContent("From OpenRouter", value: list.isEmpty ? "None" : "\(list.models.count)")
            LabeledContent("Last Checked", value: list.isEmpty ? "Never" : list.checked.formatted(.relative(presentation: .named)))
            Button {
                Task { do { try await engine.checkModels(now: true) } catch { app.say("The models could not be checked: \(error.localizedDescription)") } }
            } label: {
                HStack {
                    Text("Check Now")
                    Spacer()
                    if engine.isCheckingModels { ProgressView() }
                }
            }
            .disabled(engine.isCheckingModels)
        } footer: { Text("New models turn up by themselves. ZuChat checks once a day when you open it.") }
    }
}

/// Shows the chosen model and opens the list
struct ModelField: View {
    @Environment(Engine.self) private var engine
    @Binding var id: ID?
    var placeholder = "Select Model"
    var clears = false
    @State private var picks = false

    var body: some View {
        let model = engine.model(id)
        HStack {
            Button { picks = true } label: {
                HStack(spacing: 12) {
                    if let model { ModelIcon(name: model.slug, size: 24) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model?.title ?? placeholder).foregroundStyle(model == nil ? .secondary : .primary).lineLimit(1)
                        if model?.isGone == true { Text("No longer offered by OpenRouter").font(.footnote).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if !clears || model == nil { Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if clears, model != nil {
                Button("Clear", systemImage: "xmark.circle.fill") { id = nil }.iconInRow().foregroundStyle(.secondary)
            }
        }
        .listPanel(isPresented: $picks) { ModelPicker(selected: id) { id = $0.id } }
    }
}

struct ReasoningRow: View {
    @Binding var level: ReasoningLevel
    @State private var picks = false

    var body: some View {
        Button { picks = true } label: {
            HStack {
                RowLabel("Thinking Budget")
                Spacer()
                HStack(spacing: 6) { Image(systemName: level.symbol); Text(level.title) }.foregroundStyle(.secondary)
            }
            .contentShape(.rect)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        }
        .buttonStyle(.plain)
        .glassPanel(isPresented: $picks) { ReasoningPicker(level: level) { level = $0 } }
    }
}
