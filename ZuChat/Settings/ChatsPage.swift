import SwiftUI
import UserNotifications
import ZuChatCore

struct ChatsPage: View {
    @Environment(Engine.self) private var engine
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @AppStorage("newChatOnLaunch") private var newChatOnLaunch = true
    @State private var isRefused = false

    var body: some View {
        @Bindable var engine = engine
        let display = $engine.settings.display, starters = engine.settings.assistants.filter { !$0.isPrivate }
        Page("Chats") {
            Section {
                SwitchRow(
                    "Notify Me When a Reply Is Finished",
                    isOn: Binding { engine.settings.display.notifies } set: { on in
                        engine.settings.display.notifies = on
                        if on { Task { isRefused = await !BackgroundReplies.askForNotifications() } }
                    }
                )
                if isRefused, engine.settings.display.notifies {
                    Button { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } } label: {
                        RowLabel("Notifications Are Turned Off", "Turn them on for ZuChat in the iPhone's settings", symbol: "bell.slash")
                    }
                }
            } footer: { Text("Only while the app is in the background. A reply goes on for a while after you leave the app. iOS shows its progress and may end it to save battery; what was written so far is kept.") }
            Section {
                Picker("Open With", selection: Binding { engine.settings.startAssistantID.flatMap { id in starters.contains { $0.id == id } ? id : nil } } set: { engine.settings.startAssistantID = $0 }) {
                    Text("Last Assistant").tag(ID?.none)
                    ForEach(starters) { Text($0.title).tag(ID?.some($0.id)) }
                }
                SwitchRow("Start with a New Chat", isOn: $newChatOnLaunch)
            } footer: { Text("What the app shows when it is started. It never opens on a private assistant.") }
            Section {
                Picker("After Sending", selection: display.scrollMode) {
                    Text("Pin My Message").tag(ScrollMode.pin)
                    Text("Follow the Reply").tag(ScrollMode.follow)
                }
                SwitchRow("Send with Return", isOn: display.sendsOnReturn)
                SwitchRow("Haptics While Writing", isOn: display.haptics)
                SwitchRow("Private Keyboard", isOn: display.privateKeyboard)
            } footer: {
                Text("Your message stays at the top while the reply is written below it, or the chat scrolls along with the reply. Private Keyboard turns off autocorrect and suggestions in the whole app, which should keep the keyboard from learning what you type.")
            }
            Section {
                ContextSlider(title: "Context Window", tokens: $engine.settings.contextWindow, model: engine.model(engine.settings.chatModelID))
            } footer: { Text(ContextSlider.explanation + " An assistant can have its own.") }
            Section {
                SwitchRow("Summarise Long Chats", isOn: $engine.settings.autoCompress)
                if engine.settings.autoCompress {
                    SliderRow(title: "When Filled To", value: $engine.settings.compressThreshold, range: ZuChatCore.Settings.compressRange, step: 0.05)
                }
            } footer: { Text("Turns a chat into a summary when it fills this much of what the model can take. This needs a context window of Max.") }
            Section {
                SwitchRow("Paste Long Text as a File", isOn: display.pastesAsFile)
                if engine.settings.display.pastesAsFile {
                    SliderRow(
                        title: "Longer Than", value: Binding { Double(engine.settings.display.pasteThreshold) } set: { engine.settings.display.pasteThreshold = Int($0) },
                        range: 100...10000, step: 100, format: { "\(Int($0).formatted()) characters" }
                    )
                }
            }
        }
        .animation(.smooth, value: engine.settings.autoCompress)
        .animation(.smooth, value: engine.settings.display)
        .task(id: phase) { isRefused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }
    }
}

/// How many tokens a request may hold, from very few to as many as the model can take
struct ContextSlider: View {
    static let explanation = "How much of a chat the model gets to see. The oldest messages are left out first, but they stay in the chat. Less costs less, and Max is as much as the model can take."

    let title: String
    @Binding var tokens: Int
    let model: Model?

    var body: some View {
        let steps = ContextWindow.steps, last = steps.count - 1
        SliderRow(
            title: title,
            value: Binding { Double(tokens <= 0 ? last : steps.firstIndex { $0 >= tokens } ?? last) } set: { tokens = steps[Int($0.rounded())] },
            range: 0...Double(last), step: 1, format: { name(steps[Int($0.rounded())]) }
        )
    }

    private func name(_ step: Int) -> String {
        guard step <= 0 else { return step.formatted() }
        return model.flatMap { $0.contextLength > 0 ? "Max (\($0.contextLength.formatted()))" : nil } ?? "Max"
    }
}
