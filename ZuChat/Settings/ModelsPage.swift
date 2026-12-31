import SwiftUI
import ZuChatCore

/// The models for each job, and the list they come from
struct ModelsPage: View {
    @Environment(Engine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        Page("Models") {
            ModelSections()
            Section { SwitchRow("Name Chats Automatically", isOn: $engine.settings.autoTitle) }
            OfferSection()
        }
    }
}

/// Also a step of the first open
struct ModelSections: View {
    @Environment(Engine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        let settings = engine.settings, onDevice = settings.titlesOnDevice, problem = AppleModel.problem
        Section {
            ModelField(title: "Default Model", id: Binding { engine.settings.chatModelID } set: { engine.settings.chatModelID = $0 ?? "" })
        } header: { Text("For Your Assistants").textCase(nil) } footer: { Text("New assistants start with this model. Each can have its own.") }
        Section {
            ModelField(
                title: "Title Model", id: Binding { engine.settings.fastModelID } set: { engine.settings.fastModelID = $0 ?? "" }, thinking: $engine.settings.fastReasoning, placeholder: "Model of the Chat"
            )
            .disabled(onDevice)
            .opacity(onDevice ? 0.4 : 1)
            // It can always be turned off
            SwitchRow("Use Apple Intelligence", problem, isOn: $engine.settings.titlesOnDevice.animation()).disabled(problem != nil && !onDevice)
            if !onDevice { prompt("Prompt for Titles", isChanged: settings.titlePrompt != Prompts.title, .titlePrompt) }
        } header: {
            VStack(alignment: .leading, spacing: 3) {
                Text("For ZuChat Itself")
                Text("These do jobs inside the app, in the background.").font(.footnote)
            }
            .textCase(nil)
        } footer: {
            Text(onDevice ? "Titles are written on your iPhone, free. If that does not work, the model of the chat writes them, which costs tokens." : "Writes the title of each chat. A small model is enough.")
        }
        Section {
            ModelField(
                // Without its own, it thinks as it is told for titles
                title: "Memory", id: $engine.settings.memoryModelID, thinking: settings.memoryModelID == nil ? nil : $engine.settings.memoryReasoning,
                fallback: onDevice ? settings.chatModelID : settings.fastModelID, other: onDevice ? "Default Model" : "Same as Titles"
            )
            prompt("Prompt for Memory", isChanged: settings.memoryPrompt != Prompts.memory, .memoryPrompt)
        } footer: { Text("Sorts and saves what your assistants remember.") }
    }

    private func prompt(_ name: String, isChanged: Bool, _ route: Route) -> some View {
        PageLink("Prompt", value: isChanged ? "Edited" : "Default", route).accessibilityLabel(name)
    }
}

struct TitlePromptPage: View {
    @Environment(Engine.self) private var engine
    var body: some View {
        @Bindable var engine = engine
        PromptPage(title: "Prompt for Titles", text: $engine.settings.titlePrompt, usual: Prompts.title, note: "{content} stands for the last messages of the chat, and {locale} for the language of the iPhone.")
    }
}

struct MemoryPromptPage: View {
    @Environment(Engine.self) private var engine
    var body: some View {
        @Bindable var engine = engine
        PromptPage(title: "Prompt for Memory", text: $engine.settings.memoryPrompt, usual: Prompts.memory, note: "It also explains how memories are stored, so a change can stop them from being saved. Reset brings back the usual prompt.")
    }
}

private struct PromptPage: View {
    let title: String
    @Binding var text: String
    let usual: String
    let note: String

    var body: some View {
        Page(title, isInline: true) {
            Section {
                Button("Reset") { text = usual }.disabled(text == usual)
                TextField("Prompt", text: $text, axis: .vertical).font(.callout).lineLimit(5...30)
            } footer: { Text(note) }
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
    var placeholder = "Select Model"
    @State private var picks = false

    init(title: String, id: Binding<ID?>, thinking: Binding<ReasoningLevel>? = nil, fallback: ID? = nil, other: String? = nil, placeholder: String = "Select Model") {
        self.title = title
        _id = id
        self.thinking = thinking
        self.fallback = fallback
        self.other = other
        self.placeholder = placeholder
    }

    var body: some View {
        let model = engine.model(id)
        Button { picks = true } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if model?.isGone == true { Text("No longer offered by OpenRouter").font(.footnote).foregroundStyle(.secondary) }
                }
                .layoutPriority(1)
                Spacer(minLength: 12)
                HStack(spacing: 5) {
                    Text(model?.title ?? other ?? placeholder).truncationMode(.middle)
                    if let thinking = thinking?.wrappedValue, thinking != .auto, (model ?? engine.model(fallback))?.can(.reasoning) == true { Text(thinking.title).layoutPriority(1) }
                }
                .lineLimit(1)
                .foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listPanel(isPresented: $picks) {
            ModelPicker(selected: id?.nonBlank ?? fallback, thinking: thinking, choices: choices) { id = $0.id }
        }
    }

    private var choices: [ModelChoice] {
        var choices: [ModelChoice] = []
        if let other {
            let model = engine.model(fallback)
            choices.append(ModelChoice(title: other, detail: model?.title, symbol: "sparkles", slug: model?.slug, isSelected: engine.model(id) == nil) { id = nil })
        }
        return choices
    }
}
