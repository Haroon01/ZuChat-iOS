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
                        RowLabel("Add a Provider", "ZuChat needs an API key and a model before you can chat", symbol: "exclamationmark.triangle")
                        Button("Set Up") { app.path.append(.providers) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).frame(maxWidth: .infinity, alignment: .trailing)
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
                link("Preferences", "Notifications, UI and general settings", "slider.horizontal.3", .preferences)
                link("Assistant", "Names, prompts, memory and tools", "person.2", .assistants)
            }
            Section("Models & Services") {
                link("Default Model and Prompt", "Set default models for each feature", "sparkles", .models)
                link("Providers", "Configure AI providers", "cloud", .providers)
            }
            Section("Data Settings") {
                link("Data Backup", "Backup and restore app data", "externaldrive", .backup)
                link("Storage Management", storage ?? "Calculating…", "internaldrive", .files)
            }
            Section("About") { link("About", "About this app", "info", .about) }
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
                NavigationLink(value: Route.notifications) { RowLabel("Notifications", "Message generation notifications", symbol: "bell") }
                NavigationLink(value: Route.general) { RowLabel("General", "Chats, typing and scrolling", symbol: "gearshape") }
                NavigationLink(value: Route.interface) { RowLabel("UI Preferences", "Message display, fonts, code blocks", symbol: "textformat.size") }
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
                    "Notify When a Reply Is Finished",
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
                Text("You are only notified while the app is in the background. A reply goes on for a while after you leave the app. iOS shows its progress and may end it to save battery; what was written so far is kept.")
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
                SwitchRow("New Chat on Launch", isOn: $newChatOnLaunch)
                SwitchRow("Send with Return", isOn: display.sendsOnReturn)
                SwitchRow("Private Keyboard", isOn: display.privateKeyboard)
            } footer: {
                Text("Private Keyboard turns off autocorrect and suggestions in the whole app, which should keep the keyboard from learning what you type. Each assistant also has its own switch.")
            }
            Section {
                SwitchRow("Compress Long Chats", isOn: $engine.settings.autoCompress)
                if engine.settings.autoCompress {
                    SliderRow(title: "When Filled To", value: $engine.settings.compressThreshold, range: ZuChatCore.Settings.compressRange, step: 0.05)
                }
            } footer: { Text("Turns a chat into a summary when it fills this much of the model's context window.") }
            Section {
                Picker("After Sending", selection: display.scrollMode) {
                    Text("Pin My Message").tag(ScrollMode.pin)
                    Text("Follow the Reply").tag(ScrollMode.follow)
                }
                SwitchRow("Haptics While Writing", isOn: display.haptics)
            } footer: { Text("Your message stays at the top while the reply is written below it, or the chat scrolls along with the reply.") }
            Section {
                SwitchRow("Paste Long Text as File", isOn: display.pastesAsFile)
                if engine.settings.display.pastesAsFile {
                    SliderRow(
                        title: "Longer Than", value: Binding { Double(engine.settings.display.pasteThreshold) } set: { engine.settings.display.pasteThreshold = Int($0) },
                        range: 100...10000, step: 100, format: { Int($0).formatted() }
                    )
                }
            } footer: { Text("Text with more characters than this becomes an attachment when you paste it.") }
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
            Section {
                Picker("Message Style", selection: display.greenBubbles) {
                    Text("iMessage").tag(false)
                    Text("SMS").tag(true)
                }
                Picker("Dark Mode", selection: display.greyDark) {
                    Text("Black").tag(false)
                    Text("Dark Grey").tag(true)
                }
            } header: { Text("Colours") } footer: { Text("Your messages are blue as in iMessage or green as in SMS. Black or Dark Grey is used while your iPhone is in Dark Mode.") }
            Section {
                SwitchRow("Show User Avatar", isOn: display.showsUserAvatar)
                SwitchRow("Show Assistant Message Bubble", isOn: display.replyBubble)
                if shown.replyBubble { SwitchRow("Split Bubbles by Paragraph", isOn: display.splitsBubbles) }
                SliderRow(title: "Glass Opacity", value: $engine.settings.palette.glassOpacity, range: 0...1, step: 0.05)
            } header: { Text("Message Display") } footer: { Text("25% is the normal glass of iOS.") }
            Section {
                SwitchRow("Show Model Icon", isOn: display.showsModelIcon)
                SwitchRow("Show Model Name", isOn: display.showsModelName)
                SwitchRow("Show Cost & Speed Under Replies", isOn: display.showsTokens)
                SwitchRow("Show Context & Cost in Header", isOn: display.showsContext)
            }
            Section {
                Picker("Thinking & Tool Steps", selection: display.thinkingStyle) {
                    Text("Card").tag(ThinkingStyle.card)
                    Text("Text").tag(ThinkingStyle.text)
                }
            }
            Section {
                SwitchRow("Show Formulas (LaTeX)", isOn: display.maths)
                SwitchRow("Highlight Quoted Text", isOn: display.highlightsQuotes)
            } footer: { Text("Text in quotation marks is blue, so that dialogue stands out.") }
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
                    .iconInRow()
                }
                SliderRow(title: "Chat Font Size", value: display.fontScale, range: 0.5...2, step: 0.05)
                MarkdownView(text: "The quick brown fox jumps over the lazy dog. **Bold**, *italic* and `code` look like this in a chat.")
            }
            Section("Code Display") {
                SwitchRow("Wrap Long Lines", isOn: display.codeWraps)
                SwitchRow("Collapse Code Blocks", isOn: display.codeCollapses)
                SwitchRow("Show Line Numbers", isOn: display.codeLineNumbers)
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
            .background(isSelected ? AnyShapeStyle(theme.accent.opacity(0.15)) : AnyShapeStyle(theme.onGlass), in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(isSelected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.quaternary), lineWidth: isSelected ? 2 : 1) }
            .contentShape(.rect)
        }
        .buttonStyle(Sinking())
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
                return app.say("This is not a font that iOS can use")
            }
            display.fontName = url.lastPathComponent
            display.font = .custom
            engine.settings.display = display
            if !old.isEmpty { files.delete(old) }
            app.confirm()
        } catch { app.say("The font could not be imported: \(error.localizedDescription)") }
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
