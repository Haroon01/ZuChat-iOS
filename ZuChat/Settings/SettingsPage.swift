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
        let settings = engine.settings, last = settings.backupReminder.lastBackup
        Page("Settings") {
            if asksNotifications {
                Section {
                    Button {
                        Task {
                            engine.settings.display.notifies = await BackgroundReplies.askForNotifications()
                            withAnimation { asksNotifications = false }
                        }
                    } label: { RowLabel("Allow Notifications", "To be told when a reply is finished", symbol: "bell") }
                    .buttonStyle(.plain)
                }
            }
            Section {
                PageLink("OpenRouter", symbol: "cloud", value: settings.apiKey.isBlank ? "Add a key" : app.credit.isUnavailable ? "Unavailable" : app.credit.text, .openRouter)
                PageLink("Models", symbol: "sparkles", value: engine.model(settings.chatModelID)?.title, .models)
                PageLink("Assistants", symbol: "person.2", value: settings.assistants.count.formatted(), .assistants)
            }
            Section { CachingPicker(caching: $engine.settings.caching, symbol: "bolt") } footer: {
                Text("Makes longer chats cheaper with Claude and some Qwen models. Each assistant can have its own.")
            }
            Section {
                PageLink("Appearance", symbol: "textformat.size", .appearance)
                PageLink("Chats", symbol: "bubble.left", .chats)
            }
            Section {
                PageLink("Backup", symbol: "externaldrive", value: last == 0 ? "Never" : Date(millis: last).formatted(.relative(presentation: .named)), .backup)
                PageLink("Storage", symbol: "internaldrive", value: storage, .storage)
            }
            Section { PageLink("About", symbol: "info", value: Bundle.main.version, .about) }
        }
        .task(id: settings.apiKey) { await app.credit.update() }
        .task {
            asksNotifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
            let files = engine.store.files
            storage = await Task.detached { files.list().reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file)) }.value
        }
    }
}

extension Bundle {
    /// As on the release, such as "v0.1.1"
    var version: String { (infoDictionary?["CFBundleShortVersionString"] as? String).map { "v\($0)" } ?? "" }
}

struct AboutPage: View {
    var body: some View {
        Page("About", isInline: true) {
            Section {
                VStack(spacing: 10) {
                    Image("Logo").resizable().frame(width: 88, height: 88).accessibilityHidden(true)
                    Text("ZuChat").font(.title.bold())
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
            Section {
                LabeledContent("Version", value: Bundle.main.version)
                LabeledContent("System", value: "iOS \(UIDevice.current.systemVersion)")
            }
            Section {
                link("GitHub", "github.com/Haroon01/ZuChat-iOS", "chevron.left.forwardslash.chevron.right", "https://github.com/Haroon01/ZuChat-iOS")
                link("Licence", "GNU AGPL v3", "doc.text", "https://github.com/Haroon01/ZuChat-iOS/blob/master/LICENSE")
            }
        }
    }

    @ViewBuilder private func link(_ title: String, _ detail: String, _ symbol: String, _ url: String) -> some View {
        if let url = URL(string: url) { Link(destination: url) { RowLabel(title, detail, symbol: symbol) }.tint(.primary) }
    }
}

/// How long providers keep a chat: for all assistants, or for one that can also go by the others
struct CachingPicker: View {
    @Binding private var caching: Caching?
    private let fallback: Caching?
    private let symbol: String?

    init(caching: Binding<Caching>, symbol: String) {
        _caching = Binding { caching.wrappedValue } set: { if let new = $0 { caching.wrappedValue = new } }
        (fallback, self.symbol) = (nil, symbol)
    }

    init(caching: Binding<Caching?>, fallback: Caching) {
        _caching = caching
        (self.fallback, symbol) = (fallback, nil)
    }

    var body: some View {
        Picker(selection: $caching) {
            if let fallback { Text("Default (\(fallback.title))").tag(Caching?.none) }
            ForEach(Caching.allCases, id: \.self) { Text($0.title).tag(Caching?.some($0)) }
        } label: {
            RowLabel("Prompt Caching", symbol: symbol)
        } currentValueLabel: {
            // What Default means is in the menu and below the row
            Text(caching?.title ?? "Default")
        }
        .pickerStyle(.menu)
        .tint(.secondary)
    }
}
