import SwiftUI
import ZuChatCore

struct InstructionsPage: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let id: ID
    @State private var isFullScreen = false

    var body: some View {
        let assistant = engine.binding(assistant: id), value = assistant.wrappedValue
        Page("Instructions") {
            Section {
                TextField("What the assistant is for and how it replies", text: assistant.systemPrompt, axis: .vertical).lineLimit(4...16)
                HStack {
                    Text("Tap to insert:").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") { isFullScreen = true }.iconInRow()
                }
                FlowLayout(spacing: 6) {
                    ForEach(Placeholders.names, id: \.key) { name in
                        Button { assistant.wrappedValue.systemPrompt += "{{\(name.key)}}" } label: { Badge(text: "\(name.title): {{\(name.key)}}", color: theme.accent) }.buttonStyle(.plain)
                    }
                }
            }
            Section { SwitchRow("Let Chats Have Their Own", isOn: assistant.allowsChatPrompt) } footer: { Text("Instructions of a chat then count instead of these.") }
            Section {
                ForEach(value.presets) { message in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Picker("Role", selection: preset(message, assistant, \.role)) {
                                Text("User").tag(Role.user)
                                Text("Assistant").tag(Role.assistant)
                            }
                            .pickerStyle(.segmented)
                            Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { assistant.wrappedValue.presets.removeAll { $0.id == message.id } } }.iconInRow()
                        }
                        TextField("Content", text: Binding { message.text } set: { preset(message, assistant, \.parts).wrappedValue = [.text($0)] }, axis: .vertical).lineLimit(1...10)
                    }
                    .padding(.vertical, 4)
                }
                Button("Add", systemImage: "plus") {
                    withAnimation { assistant.wrappedValue.presets.append(Message(role: value.presets.last?.role == .user ? .assistant : .user, parts: [.text("")])) }
                }
            } header: { Text("Messages to Start With") } footer: { Text("Each new chat begins with these.") }
        }
        .fullScreenCover(isPresented: $isFullScreen) { FullScreenEditor(text: assistant.systemPrompt, prompt: "Instructions") }
    }

    private func preset<T>(_ message: Message, _ assistant: Binding<Assistant>, _ field: WritableKeyPath<Message, T>) -> Binding<T> {
        Binding { message[keyPath: field] } set: { new in
            assistant.wrappedValue.presets = assistant.wrappedValue.presets.map {
                guard $0.id == message.id else { return $0 }
                var changed = $0
                changed[keyPath: field] = new
                return changed
            }
        }
    }
}
