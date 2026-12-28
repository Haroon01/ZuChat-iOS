import SwiftUI
import UserNotifications
import ZuChatCore

struct SettingsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @State private var storage: String?
    @State private var asksNotifications = false

    var body: some View {
        @Bindable var engine = engine
        Page("Settings") {
            if !engine.settings.providers.contains(where: { $0.enabled && !$0.models.isEmpty }) {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        RowLabel("Please configure API and model", "You haven't configured API and model yet, please configure first", symbol: "exclamationmark.triangle")
                        Button("Configure") { app.path.append(.providers) }.buttonStyle(.glassProminent).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            if asksNotifications {
                Section {
                    Button {
                        Task {
                            engine.settings.display.notifies = await BackgroundReplies.askForNotifications()
                            withAnimation { asksNotifications = false }
                        }
                    } label: { RowLabel("Notification", "Allow notifications to be told when a reply is finished", symbol: "bell") }
                    .buttonStyle(.plain)
                }
            }
            Section("General Settings") {
                VStack(alignment: .leading, spacing: 12) {
                    RowLabel("Color Mode", symbol: engine.settings.colorMode == .dark ? "moon" : engine.settings.colorMode == .light ? "sun.max" : "circle.lefthalf.filled")
                    Picker("Color Mode", selection: $engine.settings.colorMode) {
                        Text("System").tag(ColorMode.system)
                        Text("Light").tag(ColorMode.light)
                        Text("Dark").tag(ColorMode.dark)
                    }
                    .pickerStyle(.segmented)
                }
                link("Preferences", "Theme, notifications, UI and general settings", "slider.horizontal.3", .preferences)
                link("Assistant", "Set up personalized assistants (agents)", "face.smiling", .assistants)
            }
            Section("Models & Services") {
                link("Default Model and Prompt", "Set default models for each feature", "wand.and.stars", .models)
                link("Providers", "Configure AI providers", "cpu", .providers)
            }
            Section("Data Settings") {
                link("Data Backup", "Backup and restore app data", "externaldrive", .backup)
                link("Storage Management", storage ?? "Calculating...", "photo.on.rectangle", .files)
            }
            Section("About") { link("About", "About this app", "hand.wave", .about) }
        }
        .task {
            asksNotifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
            let files = engine.store.files
            storage = await Task.detached {
                let list = files.list()
                return String(format: "%d files, %.2f MB", list.count, Double(list.reduce(0) { $0 + $1.bytes }) / 1_048_576)
            }.value
        }
    }

    private func link(_ title: String, _ detail: String, _ symbol: String, _ route: Route) -> some View {
        NavigationLink(value: route) { RowLabel(title, detail, symbol: symbol) }
    }
}

struct PreferencesPage: View {
    var body: some View {
        Page("Preferences") {
            Section {
                NavigationLink(value: Route.theme) { RowLabel("Theme", "Accent colour, dark mode and other colours", symbol: "sun.max") }
                NavigationLink(value: Route.notifications) { RowLabel("Notifications", "Message generation notifications", symbol: "bell") }
                NavigationLink(value: Route.general) { RowLabel("General", "Interaction behavior, scrolling, input settings", symbol: "gearshape") }
                NavigationLink(value: Route.interface) { RowLabel("UI Preferences", "Message display, fonts, code blocks", symbol: "paintpalette") }
            }
        }
    }
}

struct NotificationsPage: View {
    @Environment(Engine.self) private var engine
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var isRefused = false

    var body: some View {
        @Bindable var engine = engine
        Page("Notifications") {
            Section {
                SwitchRow(
                    "Enable notification after message generated", "Show a notification when a message is generated if the app is not in the foreground",
                    isOn: Binding { engine.settings.display.notifies } set: { on in
                        engine.settings.display.notifies = on
                        if on { Task { isRefused = await !BackgroundReplies.askForNotifications() } }
                    }
                )
                if isRefused, engine.settings.display.notifies {
                    Button { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } } label: {
                        RowLabel("Notifications are turned off", "Turn them on for ZuChat in the iPhone's settings", symbol: "bell.slash")
                    }
                }
            } header: { Text("Background generation") } footer: {
                Text("A reply goes on for a while after you leave the app. iOS shows its progress and may end it to save battery; what was written so far is kept.")
            }
        }
        .task(id: phase) { isRefused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
    }
}

struct GeneralPage: View {
    @Environment(Engine.self) private var engine
    @AppStorage("newChatOnLaunch") private var newChatOnLaunch = true

    var body: some View {
        @Bindable var engine = engine
        let display = $engine.settings.display
        Page("General") {
            Section {
                SwitchRow("New chat on launch", "Create a new conversation when the app starts", isOn: $newChatOnLaunch)
                SwitchRow("Send on Enter", "Press Return to send message instead of adding a new line", isOn: display.sendsOnReturn)
                SwitchRow("Private Keyboard", "Turns off autocorrect and suggestions in the whole app, which should keep the keyboard from learning what you type. Each assistant also has its own switch.", isOn: display.privateKeyboard)
            }
            Section {
                SwitchRow("Auto-compress Context", "Automatically compress the history into a summary when context usage exceeds the set ratio", isOn: $engine.settings.autoCompress)
                if engine.settings.autoCompress {
                    SliderRow(title: "Trigger Ratio", detail: "Relative to the chat model's context window", value: $engine.settings.compressThreshold, range: ZuChatCore.Settings.compressRange, step: 0.05)
                }
            }
            Section {
                SwitchRow("Show Message Jumper", "Display quick jump buttons on the right when scrolling the chat list", isOn: display.showsJumper)
                if engine.settings.display.showsJumper {
                    SwitchRow("Message Jumper Position", "Move Message Jumper to left side", isOn: display.jumperOnLeft)
                }
                VStack(alignment: .leading, spacing: 10) {
                    RowLabel("After sending", "Keep your message at the top, or scroll along with the reply")
                    Picker("After sending", selection: display.scrollMode) {
                        Text("Pin my message").tag(ScrollMode.pin)
                        Text("Follow reply").tag(ScrollMode.follow)
                    }
                    .pickerStyle(.segmented)
                }
                SwitchRow("Message Generation Haptic Effect", "Enable haptic feedback when messages are being generated", isOn: display.haptics)
            }
            Section {
                SwitchRow("Paste Long Text as File", "When pasting text exceeds the threshold, automatically save it as a file attachment", isOn: display.pastesAsFile)
                if engine.settings.display.pastesAsFile {
                    SliderRow(
                        title: "Text Length Threshold", value: Binding { Double(engine.settings.display.pasteThreshold) } set: { engine.settings.display.pasteThreshold = Int($0) },
                        range: 100...10000, step: 100, format: { Int($0).formatted() }
                    )
                }
            }
        }
        .animation(.smooth, value: engine.settings)
    }
}

struct InterfacePage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var importsFont = false

    var body: some View {
        @Bindable var engine = engine
        let display = $engine.settings.display, shown = engine.settings.display
        Page("UI Preferences") {
            Section("Message Display") {
                SwitchRow("Show User Avatar", "Whether to display user avatar in chat messages", isOn: display.showsUserAvatar)
                SwitchRow("Show Assistant Message Bubble", "Whether to show bubble background for assistant messages", isOn: display.replyBubble)
                if shown.replyBubble { SwitchRow("Split Bubbles by Paragraph", "Show each paragraph of an assistant reply in its own bubble", isOn: display.splitsBubbles) }
                SliderRow(title: "Bubble Opacity", value: display.bubbleOpacity, range: 0.1...1, step: 0.1)
            }
            Section {
                SwitchRow("Chat List Model Icon", "Whether to display model icons in chat list messages", isOn: display.showsModelIcon)
                SwitchRow("Show Model Name", "Whether to display model names in chat messages", isOn: display.showsModelName)
                SwitchRow("Show Date and Time in Message", "Show date and time below each message", isOn: display.showsTime)
                SwitchRow("Show Token & Context Stats", "Display token usage and message count", isOn: display.showsTokens)
            }
            Section {
                SwitchRow("Show Thinking Content", "Whether to expand and show the thinking process by default during generation", isOn: display.showsThinking)
                SwitchRow("Auto Collapse Thinking", "Automatically collapse thinking content after thinking is complete", isOn: display.closesThinking)
                Picker("Thinking & tool steps style", selection: display.thinkingStyle) {
                    Text("Card").tag(ThinkingStyle.card)
                    Text("Text").tag(ThinkingStyle.text)
                }
            }
            Section {
                SwitchRow("Enable LaTeX Rendering", "Render mathematical expressions and formulas using LaTeX syntax", isOn: display.maths)
                SwitchRow("Highlight Quoted Text", "Color text inside quotation marks with the theme color to make character dialogue stand out", isOn: display.highlightsQuotes)
            }
            Section("Chat Font") {
                HStack(spacing: 10) {
                    font("Default", .system)
                    font("Serif", .serif)
                    font("Monospace", .monospace)
                    font("Custom", .custom)
                }
                if shown.font == .custom {
                    HStack {
                        RowLabel("Custom Font", shown.fontName.nonBlank ?? "No custom font imported. Supports .ttf, .otf, and .ttc files.")
                        Spacer()
                        Button("Import custom font", systemImage: "folder") { importsFont = true }
                        if !shown.fontPath.isEmpty {
                            Button("Remove custom font", systemImage: "trash", role: .destructive) {
                                engine.store.files.delete(shown.fontPath)
                                engine.settings.display.fontPath = ""
                                engine.settings.display.fontName = ""
                            }
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                }
                SliderRow(title: "Chat Font Size", value: display.fontScale, range: 0.5...2, step: 0.05)
                MarkdownView(text: "The quick brown fox jumps over the lazy dog. **Bold**, *italic* and `code` look like this in a chat.")
            }
            Section("Code Display") {
                SwitchRow("Code Block Auto Wrap", "Automatically wrap long lines in code blocks", isOn: display.codeWraps)
                SwitchRow("Code Block Auto Collapse", "Automatically collapse code blocks by default", isOn: display.codeCollapses)
                SwitchRow("Show Line Numbers", "Display line numbers in code blocks", isOn: display.codeLineNumbers)
                CodeBlock(code: "func greet(_ name: String) -> String {\n    // A comment\n    \"Hello, \\(name)! This is a long line that shows what happens at the edge.\"\n}", language: "swift")
            }
        }
        .animation(.smooth, value: shown.replyBubble)
        .animation(.smooth, value: shown.font)
        .fileImporter(isPresented: $importsFont, allowedContentTypes: [.font]) { result in
            guard let url = try? result.get() else { return }
            importFont(url)
        }
    }

    private func font(_ name: String, _ kind: ChatFont) -> some View {
        let isSelected = engine.settings.display.font == kind
        var display = engine.settings.display
        display.font = kind
        return Button { engine.settings.display.font = kind } label: {
            VStack(spacing: 6) {
                Text("Aa").font(ChatFonts.font(display, size: 22))
                Text(name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 68)
            .glassEffect(isSelected ? .regular.tint(theme.accent.opacity(0.3)).interactive() : theme.glass.interactive(), in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(isSelected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.quaternary), lineWidth: isSelected ? 2 : 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func importFont(_ url: URL) {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        let files = engine.store.files, old = engine.settings.display.fontPath
        var display = engine.settings.display
        do {
            display.fontPath = try files.add(url, folder: "fonts")
            guard ChatFonts.custom(display) != nil else {
                files.delete(display.fontPath)
                return app.say("Failed to import font: invalid font file")
            }
            display.fontName = url.lastPathComponent
            display.font = .custom
            engine.settings.display = display
            if !old.isEmpty { files.delete(old) }
            app.say("Custom font imported")
        } catch { app.say("Failed to import font: \(error.localizedDescription)") }
    }
}

struct AboutPage: View {
    var body: some View {
        Page("About", isInline: true) {
            Section {
                VStack(spacing: 10) {
                    Image("Logo").resizable().frame(width: 96, height: 96).clipShape(.rect(cornerRadius: 22)).accessibilityHidden(true)
                    Text("ZuChat").font(.title.bold())
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            Section {
                let info = Bundle.main.infoDictionary
                LabeledContent("Version", value: "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))")
                LabeledContent("System", value: "iOS \(UIDevice.current.systemVersion)")
            }
            Section {
                link("Github", "github.com/Haroon01/ZuChat-iOS", "chevron.left.forwardslash.chevron.right", "https://github.com/Haroon01/ZuChat-iOS")
                link("Based on RikkaHub", "github.com/rikkahub/rikkahub", "arrow.triangle.branch", "https://github.com/rikkahub/rikkahub")
                link("License", "GNU AGPL v3", "doc.text", "https://github.com/Haroon01/ZuChat-iOS/blob/master/LICENSE")
            }
        }
    }

    @ViewBuilder private func link(_ title: String, _ detail: String, _ symbol: String, _ url: String) -> some View {
        if let url = URL(string: url) { Link(destination: url) { RowLabel(title, detail, symbol: symbol) } }
    }
}
