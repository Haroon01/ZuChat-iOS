import SwiftUI
import ZuChatCore

/// The models for each job, and the prompt for titles
struct ModelsPage: View {
    @Environment(Engine.self) private var engine
    @State private var showsPrompts = false

    var body: some View {
        @Bindable var engine = engine
        Page("Model Settings") {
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
                    Button("Reset to default") { engine.settings.titlePrompt = Prompts.title }.disabled(engine.settings.titlePrompt == Prompts.title)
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
                    SwitchRow("Auto-generate Conversation Titles", isOn: $engine.settings.autoTitle)
                }
                Section {
                    RowLabel("Memory Consolidation Model", "Model used to organize conversations into long-term memory; uses the fast model when not set", symbol: "brain")
                    ModelField(id: $engine.settings.memoryModelID, placeholder: "Same as fast model", clears: true)
                    ReasoningRow(level: $engine.settings.memoryReasoning)
                }
            }
        }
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
        let model = engine.settings.model(id)
        HStack {
            Button { picks = true } label: {
                HStack(spacing: 12) {
                    if let model { ModelIcon(name: model.slug, size: 24) }
                    Text(model?.title ?? placeholder).foregroundStyle(model == nil ? .secondary : .primary).lineLimit(1)
                    Spacer()
                    if !clears || model == nil { Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if clears, model != nil {
                Button("Clear", systemImage: "xmark.circle.fill") { id = nil }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small).foregroundStyle(.secondary)
            }
        }
        .glassPanel(isPresented: $picks) { ModelPicker(selected: id) { id = $0.id } }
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
