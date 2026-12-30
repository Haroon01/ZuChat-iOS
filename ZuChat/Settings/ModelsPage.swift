import SwiftUI
import ZuChatCore

/// The models for each job, and the list they come from
struct ModelsPage: View {
    @Environment(Engine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        let settings = engine.settings, onDevice = settings.titlesOnDevice
        Page("Models") {
            Section {
                ModelField(title: "Chats", id: Binding { engine.settings.chatModelID } set: { engine.settings.chatModelID = $0 ?? "" })
                ModelField(
                    title: "Titles", id: Binding { engine.settings.fastModelID } set: { engine.settings.fastModelID = $0 ?? "" }, thinking: $engine.settings.fastReasoning,
                    onDevice: $engine.settings.titlesOnDevice, placeholder: "Model of the Chat"
                )
                ModelField(
                    // Without its own, it thinks as it is told for titles
                    title: "Memory", id: $engine.settings.memoryModelID, thinking: settings.memoryModelID == nil ? nil : $engine.settings.memoryReasoning,
                    fallback: onDevice ? settings.chatModelID : settings.fastModelID, other: onDevice ? "Same as Chats" : "Same as Above"
                )
            } header: { Text("Used for") } footer: {
                Text((onDevice ? "Titles are written on this iPhone. When that does not work, the model of the chat writes them, which costs tokens. " : "") + "Each assistant can have a model of its own for its chats.")
            }
            OfferSection()
            Section {
                SwitchRow("Name Chats Automatically", isOn: $engine.settings.autoTitle)
                if !onDevice { PageLink("Prompt for Titles", .titlePrompt) }
            }
        }
        .animation(.smooth, value: onDevice)
    }
}

struct TitlePromptPage: View {
    @Environment(Engine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        Page("Prompt for Titles", isInline: true) {
            Section {
                TextField("Prompt", text: $engine.settings.titlePrompt, axis: .vertical).font(.callout).lineLimit(5...30)
                Button("Reset") { engine.settings.titlePrompt = Prompts.title }.disabled(engine.settings.titlePrompt == Prompts.title)
            } footer: { Text("{content} stands for the last messages of the chat, and {locale} for the language of the iPhone.") }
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

/// A row with the chosen model, which opens the list
struct ModelField: View {
    @Environment(Engine.self) private var engine
    let title: String
    @Binding var id: ID?
    /// How hard it thinks, which is chosen in the same sheet
    var thinking: Binding<ReasoningLevel>?
    /// The one in use while none is chosen here
    var fallback: ID?
    /// What the list calls that one. Without a name for it, a model has to be chosen.
    var other: String?
    /// Whether Apple's model does it, where that is possible
    var onDevice: Binding<Bool>?
    var placeholder = "Select Model"
    @State private var picks = false

    init(
        title: String, id: Binding<ID?>, thinking: Binding<ReasoningLevel>? = nil, fallback: ID? = nil, other: String? = nil,
        onDevice: Binding<Bool>? = nil, placeholder: String = "Select Model"
    ) {
        self.title = title
        _id = id
        self.thinking = thinking
        self.fallback = fallback
        self.other = other
        self.onDevice = onDevice
        self.placeholder = placeholder
    }

    private var isOnDevice: Bool { onDevice?.wrappedValue == true }

    var body: some View {
        let model = isOnDevice ? nil : engine.model(id)
        Button { picks = true } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if model?.isGone == true { Text("No longer offered by OpenRouter").font(.footnote).foregroundStyle(.secondary) }
                }
                .layoutPriority(1)
                Spacer(minLength: 12)
                HStack(spacing: 5) {
                    Text(isOnDevice ? "Apple Intelligence" : model?.title ?? other ?? placeholder).truncationMode(.middle)
                    if !isOnDevice, let thinking = thinking?.wrappedValue, thinking != .auto, (model ?? engine.model(fallback))?.can(.reasoning) == true { Text(thinking.title).layoutPriority(1) }
                }
                .lineLimit(1)
                .foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listPanel(isPresented: $picks) {
            ModelPicker(selected: id?.nonBlank ?? fallback, thinking: thinking, choices: choices) {
                onDevice?.wrappedValue = false
                id = $0.id
            }
        }
    }

    private var choices: [ModelChoice] {
        var choices: [ModelChoice] = []
        if let onDevice {
            let problem = AppleModel.problem
            choices.append(ModelChoice(title: "Apple Intelligence", detail: problem ?? "On this iPhone, free", symbol: "apple.intelligence", isSelected: onDevice.wrappedValue, isEnabled: problem == nil) { onDevice.wrappedValue = true })
        }
        if let other {
            let model = engine.model(fallback)
            choices.append(ModelChoice(title: other, detail: model?.title, symbol: "sparkles", slug: model?.slug, isSelected: engine.model(id) == nil) { id = nil })
        }
        return choices
    }
}
