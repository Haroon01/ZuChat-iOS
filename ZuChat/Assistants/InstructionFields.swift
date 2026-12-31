import SwiftUI
import ZuChatCore

/// The questions that the instructions are made of, or the instructions themselves
struct InstructionFields: View {
    @Environment(\.theme) private var theme
    @Binding var assistant: Assistant
    @Binding var isAdvanced: Bool
    @State private var isFullScreen = false
    @State private var showsSent = false

    var body: some View {
        if assistant.writesOwn { own } else { questions }
    }

    // MARK: The questions

    @ViewBuilder private var questions: some View {
        question("What is my role?", $assistant.setup.role)
        question("How should I sound?", $assistant.setup.tone)
        question("Anything I should know about you?", $assistant.setup.about)
        question("What should I keep track of?", $assistant.setup.tracked, note: "For example, movies you have watched or want to watch.", lines: 3)
        Section {
            SwitchRow("Follow-up Questions", isOn: $assistant.setup.asksFollowUps)
            SwitchRow("Less Praise", isOn: $assistant.setup.praisesLess)
            SwitchRow("Fewer Emoji", isOn: $assistant.setup.usesFewerEmoji)
        }
        Section {
            Button { withAnimation(.snappy) { isAdvanced.toggle() } } label: {
                HStack {
                    Text("Advanced")
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isAdvanced ? 90 : 0)).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isAdvanced ? "Open" : "Closed")
            if isAdvanced {
                Button("See What’s Sent") { showsSent = true }.sheet(isPresented: $showsSent) { SentSheet(assistant: assistant) }
                Button("Write It Myself") {
                    // Begins with what the answers make
                    if assistant.systemPrompt.isBlank { assistant.systemPrompt = assistant.setup.text }
                    withAnimation { assistant.writesOwn = true }
                }
            }
        }
    }

    private func question(_ title: String, _ text: Binding<String>, note: String? = nil, lines: Int = 1) -> some View {
        Section {
            TextField("", text: text, axis: .vertical).lineLimit(lines...12).accessibilityLabel(title)
        } header: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
            .textCase(nil)
        }
    }

    // MARK: The text itself

    @ViewBuilder private var own: some View {
        Section {
            TextField("What the assistant is for and how it replies", text: Binding { assistant.systemPrompt } set: { write($0) }, axis: .vertical).lineLimit(4...16)
            HStack {
                Text("Tap to insert:").font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Full screen", systemImage: "arrow.up.left.and.arrow.down.right") { isFullScreen = true }
                    .iconInRow()
                    .fullScreenCover(isPresented: $isFullScreen) { FullScreenEditor(text: Binding { assistant.systemPrompt } set: { write($0) }, prompt: "Instructions") }
            }
            FlowLayout(spacing: 6) {
                ForEach(Placeholders.names, id: \.key) { name in
                    Button { write(assistant.systemPrompt + "{{\(name.key)}}") } label: { Badge(text: "\(name.title): {{\(name.key)}}", color: theme.accent) }.buttonStyle(.plain)
                }
            }
        }
        Section {
            Button("Use the Questions") {
                // Text that nobody changed is not worth keeping
                if assistant.systemPrompt == assistant.setup.text { assistant.systemPrompt = "" }
                withAnimation { assistant.writesOwn = false }
            }
        } footer: { Text("Your text is kept, but the answers to a few questions are sent instead.") }
    }

    /// Stays its own text also once it is empty
    private func write(_ text: String) {
        var new = assistant
        new.writesOwn = true
        new.systemPrompt = text
        assistant = new
    }
}

/// What the answers make
private struct SentSheet: View {
    @Environment(\.dismiss) private var dismiss
    let assistant: Assistant

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(assistant.instructions.nonBlank ?? "Nothing yet.").font(.callout.monospaced()).textSelection(.enabled)
                    Text("ZuChat adds how to use the tools and the memory that are turned on.").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("What’s Sent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

extension Assistant {
    /// What it is for, in a list
    var summary: String? { (writesOwn ? [systemPrompt] : [setup.role, setup.tone, setup.about, setup.tracked]).compactMap(\.nonBlank).first?.trimmed }
}
