import SwiftUI
import ZuChatCore

/// The first open, for someone who has nothing in the app yet
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var path = NavigationPath()
    @State private var opens = false
    @State private var isRestoring = false

    fileprivate enum Step { case key, models, assistant, restored }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 6) {
                Image("Logo").resizable().frame(width: 96, height: 96).padding(.bottom, 10).accessibilityHidden(true)
                Text("ZuChat").font(.largeTitle.bold())
                Text("Your assistants, on your iPhone.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.page.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    BigButton("Get Started") { path.append(Step.key) }
                    Button("Restore a Backup") { opens = true }.frame(minHeight: 44)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .key: KeyStep { path.append(Step.models) }
                case .models: ModelStep { path.append(Step.assistant) }
                case .assistant: AssistantStep()
                case .restored: RestoredStep()
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .titlePrompt: TitlePromptPage()
                case .memoryPrompt: MemoryPromptPage()
                default: EmptyView()
                }
            }
            .fileImporter(isPresented: $opens, allowedContentTypes: [.zip]) { picked in if let url = try? picked.get() { restore(url) } }
        }
        .disabled(isRestoring)
        .overlay { if isRestoring { ProgressView("Restoring…").padding(28).glassEffect(.regular, in: .rect(cornerRadius: 26)) } }
    }

    private func restore(_ url: URL) {
        isRestoring = true
        Task {
            do {
                try await app.restore(url)
                path.append(Step.restored)
            } catch { app.say("The backup could not be restored: \(error.localizedDescription)") }
            isRestoring = false
        }
    }
}

/// The frame of a step: what it is about, and the button that leads on
private struct StepPage<Content: View>: View {
    let title: String
    var detail: String?
    let button: String
    var canGoOn = true
    let onDone: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        Page("", isInline: true) {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    if let detail { Text(detail).foregroundStyle(.secondary) }
                }
                .listRowBackground(Color.clear)
                // The corners of a row would cut off its last line
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 14, trailing: 4))
            }
            content
        }
        .safeAreaBar(edge: .bottom) { BigButton(button, action: onDone).disabled(!canGoOn) }
        .scrollEdgeEffectStyle(CommandLine.arguments.contains("--fade=hard") ? .hard : .soft, for: .bottom)
    }
}

private struct BigButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32) }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
    }
}

private struct KeyStep: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @State private var check = KeyCheck()
    let onDone: () -> Void

    var body: some View {
        @Bindable var engine = engine
        let key = engine.settings.apiKey
        StepPage(title: "Connect OpenRouter", detail: "Paste your key. It stays on your iPhone and is used only with OpenRouter.", button: "Continue", canGoOn: !key.isBlank && check.mayWork, onDone: onDone) {
            Section {
                SecureField("sk-or-…", text: $engine.settings.apiKey).accessibilityLabel("API Key").plainInput()
            } header: { Text("API Key").textCase(nil) } footer: {
                if !key.isBlank { status }
            }
            if let url = URL(string: OpenRouter.keysPage) { Section { Link("Get a key", destination: url) } }
        }
        .task(id: key) { await check.run(app) }
    }

    @ViewBuilder private var status: some View {
        switch check.status {
        case .checking: Text("Checking…")
        case .works: if app.credit.isEmpty { Text("This key has no credit left.").foregroundStyle(.orange) } else { Text("Connected").foregroundStyle(.green) }
        case .refused: Text("That key doesn’t work.").foregroundStyle(.orange)
        case .unknown(let reason): Text(reason)
        }
    }
}

private struct ModelStep: View {
    let onDone: () -> Void
    var body: some View {
        StepPage(title: "Choose Your Models", detail: "You can change these later in Settings.", button: "Continue", onDone: onDone) { ModelSections() }
    }
}

private struct AssistantStep: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @State private var isAdvanced = false

    var body: some View {
        StepPage(title: "Set Up Your First Assistant", button: "Done", onDone: { app.endWelcome() }) {
            InstructionFields(assistant: engine.binding(assistant: engine.settings.assistantID), isAdvanced: $isAdvanced)
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Skip", action: app.endWelcome) } }
    }
}

/// A backup cannot hold the permission for the folder of the automatic ones
private struct RestoredStep: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var chooses = false

    var body: some View {
        VStack(spacing: 8) {
            Text("Restored").font(.title.bold())
            Text("Choose your backup folder again to keep automatic backups on.").foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                BigButton("Choose Folder") { chooses = true }
                Button("Not Now", action: app.endWelcome).frame(minHeight: 44)
            }
        }
        // There is nothing to go back to
        .navigationBarBackButtonHidden()
        .fileImporter(isPresented: $chooses, allowedContentTypes: [.folder]) { picked in
            guard let folder = try? picked.get() else { return }
            app.backups.plan.isOn = true
            app.backups.choose(folder)
            app.endWelcome()
        }
    }
}
