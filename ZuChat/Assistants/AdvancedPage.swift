import SwiftUI
import ZuChatCore

/// What is best left alone, unless one knows why
struct AdvancedPage: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let id: ID

    var body: some View {
        let assistant = engine.binding(assistant: id), value = assistant.wrappedValue
        Page("Advanced") {
            Section {
                optional("Temperature", assistant.temperature, 0...2, 0.05)
                optional("Top P", assistant.topP, 0...1, 0.05)
                LabeledContent("Longest Reply") {
                    HStack(spacing: 5) {
                        TextField("No Limit", text: .number(Binding { value.maxTokens } set: { assistant.wrappedValue.maxTokens = $0 == 0 ? nil : $0 }))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Longest Reply")
                        if value.maxTokens != nil { Text("tokens") }
                    }
                }
            } footer: { Text("Temperature is usually 1, and best left alone for models that think. A reply that reaches the longest one stops in the middle.") }
            Section {
                SwitchRow("Show Replies as They Are Written", isOn: assistant.streams)
                let isEverywhere = engine.settings.display.privateKeyboard
                SwitchRow("Private Keyboard", isOn: isEverywhere ? .constant(true) : assistant.privateKeyboard).disabled(isEverywhere)
            } footer: {
                Text(engine.settings.display.privateKeyboard ? "Private Keyboard is already on for the whole app, under Chats."
                    : "Private Keyboard turns off autocorrect and suggestions for this assistant, which should keep the keyboard from learning what you type.")
            }
            Section {
                LongText("Message Template", prompt: "{{ message }}", lines: 2...10, text: assistant.template).font(.callout.monospaced()).plainInput()
                if value.template != "{{ message }}" { Button("Reset") { assistant.wrappedValue.template = "{{ message }}" } }
                if value.template.firstMatch(of: /\{\{-?\s*message/) == nil {
                    Label("Without {{ message }}, what you write is not sent", systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.red)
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
            } header: { Text("Message Template") } footer: {
                Text("How each message is written when it is sent to the model. Usually there is no need to change it. It can hold {{ role }}, {{ message }}, {{ time }} and {{ date }}.")
            }
            Section {
                ForEach(value.regexes) { rule in
                    RegexRow(rule: Binding { assistant.wrappedValue.regexes.first { $0.id == rule.id } ?? rule } set: { new in
                        assistant.wrappedValue.regexes = assistant.wrappedValue.regexes.map { $0.id == new.id ? new : $0 }
                    }) { withAnimation { assistant.wrappedValue.regexes.removeAll { $0.id == rule.id } } }
                }
                Button("Add", systemImage: "plus") { withAnimation { assistant.wrappedValue.regexes.append(RegexRule()) } }
            } header: { Text("Replacement Rules") } footer: { Text("Regular expressions that change messages before they are sent or shown.") }
        }
        .endsWriting()
    }

    private func optional(_ title: String, _ value: Binding<Double?>, _ range: ClosedRange<Double>, _ step: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SwitchRow(title, isOn: Binding { value.wrappedValue != nil } set: { on in withAnimation { value.wrappedValue = on ? 1 : nil } })
            if let number = value.wrappedValue {
                HStack {
                    Slider(value: Binding { value.wrappedValue ?? 1 } set: { value.wrappedValue = ($0 * 100).rounded() / 100 }, in: range, step: step) { Text(title) }
                    Text(number.formatted(.number.precision(.fractionLength(2)))).font(.subheadline.monospacedDigit()).frame(width: 44, alignment: .trailing)
                }
            }
        }
    }
}

private struct RegexRow: View {
    @Binding var rule: RegexRule
    let onDelete: () -> Void

    var body: some View {
        DisclosureGroup {
            FieldRow(title: "Name", text: $rule.name)
            FieldRow(title: "Find (Regular Expression)", axis: .vertical, text: $rule.find).plainInput()
            if !rule.find.isEmpty, (try? NSRegularExpression(pattern: rule.find)) == nil { Text("This pattern is not valid").font(.footnote).foregroundStyle(.red) }
            FieldRow(title: "Replace With", axis: .vertical, text: $rule.replacement).plainInput()
            Toggle("Your Messages", isOn: scope(.user))
            Toggle("Replies", isOn: scope(.assistant))
            SwitchRow("Only Change What Is Shown", isOn: $rule.visualOnly)
            Button("Delete", systemImage: "trash", role: .destructive) { onDelete() }
        } label: {
            Toggle(rule.name.nonBlank ?? "Unnamed", isOn: $rule.enabled).padding(.trailing, 8)
        }
    }

    private func scope(_ scope: RegexScope) -> Binding<Bool> {
        Binding { rule.scopes.contains(scope) } set: { on in
            rule.scopes.removeAll { $0 == scope }
            if on { rule.scopes.append(scope) }
        }
    }
}
