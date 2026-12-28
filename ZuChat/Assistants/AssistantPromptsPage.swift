import SwiftUI
import ZuChatCore

struct AssistantPromptsPage: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let id: ID
    @State private var isFullScreen = false

    var body: some View {
        let assistant = engine.binding(assistant: id), value = assistant.wrappedValue
        Page("Prompts") {
            Section {
                TextField("System Prompt", text: assistant.systemPrompt, axis: .vertical).lineLimit(4...16)
                HStack {
                    Text("Available variables: ").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") { isFullScreen = true }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                }
                FlowLayout(spacing: 6) {
                    ForEach(Placeholders.names, id: \.key) { name in
                        Button { assistant.wrappedValue.systemPrompt += "{{\(name.key)}}" } label: { Badge(text: "\(name.title): {{\(name.key)}}", color: theme.accent) }.buttonStyle(.plain)
                    }
                }
                SwitchRow("Per-Conversation System Prompt", "Allow each conversation to override the assistant's system prompt", isOn: assistant.allowsChatPrompt)
            } header: { Text("System Prompt") }
            Section {
                TextField("{{ message }}", text: assistant.template, axis: .vertical).font(.callout.monospaced()).lineLimit(2...10).plainInput()
                if value.template != "{{ message }}" { Button("Reset to default") { assistant.wrappedValue.template = "{{ message }}" } }
                if value.template.firstMatch(of: /\{\{-?\s*message/) == nil {
                    Label("Template does not contain {{ message }}, user messages will not be sent", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Preview:").font(.footnote).foregroundStyle(.secondary)
                    Text(value.rendered("Hello!", role: .user))
                        .foregroundStyle(theme.bubbleText)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(theme.bubble, in: .rect(cornerRadius: Corner.block))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(value.rendered("Hi, how can I help?", role: .assistant))
                }
            } header: { Text("Message Content Template") } footer: {
                Text("Controls the content format of chat messages before being sent to the LLM, usually no need to modify.\nVariables: Role {{ role }}, Content {{ message }}, Time {{ time }}, Date {{ date }}")
            }
            Section {
                ForEach(value.presets) { message in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Picker("Role", selection: preset(message, assistant, \.role)) {
                                Text("User").tag(Role.user)
                                Text("Assistant").tag(Role.assistant)
                            }
                            .pickerStyle(.segmented)
                            Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { assistant.wrappedValue.presets.removeAll { $0.id == message.id } } }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small)
                        }
                        TextField("Content", text: Binding { message.text } set: { preset(message, assistant, \.parts).wrappedValue = [.text($0)] }, axis: .vertical).lineLimit(1...10)
                    }
                    .padding(.vertical, 4)
                }
                Button("Add", systemImage: "plus") {
                    withAnimation { assistant.wrappedValue.presets.append(Message(role: value.presets.last?.role == .user ? .assistant : .user, parts: [.text("")])) }
                }
            } header: { Text("Preset Chat Messages") } footer: { Text("Set initial conversation messages") }
            Section {
                ForEach(value.regexes) { rule in
                    RegexRow(rule: Binding { assistant.wrappedValue.regexes.first { $0.id == rule.id } ?? rule } set: { new in
                        assistant.wrappedValue.regexes = assistant.wrappedValue.regexes.map { $0.id == new.id ? new : $0 }
                    }) { withAnimation { assistant.wrappedValue.regexes.removeAll { $0.id == rule.id } } }
                }
                Button("Add", systemImage: "plus") { withAnimation { assistant.wrappedValue.regexes.append(RegexRule()) } }
            } header: { Text("Message Regexes") } footer: { Text("Define regex patterns to transform messages before sending/receiving") }
        }
        .fullScreenCover(isPresented: $isFullScreen) { FullScreenEditor(text: assistant.systemPrompt, prompt: "System Prompt") }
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

private struct RegexRow: View {
    @Binding var rule: RegexRule
    let onDelete: () -> Void
    @State private var asksDelete = false

    var body: some View {
        DisclosureGroup {
            FieldRow(title: "Name", text: $rule.name)
            FieldRow(title: "Find Regex", axis: .vertical, text: $rule.find).plainInput()
            if !rule.find.isEmpty, (try? NSRegularExpression(pattern: rule.find)) == nil { Text("This pattern is not valid").font(.footnote).foregroundStyle(.red) }
            FieldRow(title: "Replace String", axis: .vertical, text: $rule.replacement).plainInput()
            Toggle("User", isOn: scope(.user))
            Toggle("Assistant", isOn: scope(.assistant))
            SwitchRow("Visual Only", "Affects display only, not actual message", isOn: $rule.visualOnly)
            Button("Delete", systemImage: "trash", role: .destructive) { asksDelete = true }
        } label: {
            Toggle(rule.name.nonBlank ?? "Unnamed", isOn: $rule.enabled).padding(.trailing, 8)
        }
        .confirmation("Confirm Delete", isPresented: $asksDelete, message: "Are you sure you want to delete \"\(rule.name.nonBlank ?? "Unnamed")\"? This action cannot be undone.", action: onDelete)
    }

    private func scope(_ scope: RegexScope) -> Binding<Bool> {
        Binding { rule.scopes.contains(scope) } set: { on in
            rule.scopes.removeAll { $0 == scope }
            if on { rule.scopes.append(scope) }
        }
    }
}
