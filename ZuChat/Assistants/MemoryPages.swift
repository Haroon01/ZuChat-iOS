import SwiftUI
import ZuChatCore

struct AssistantMemoryPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let id: ID
    @State private var showsSettings = false
    @State private var files: [MemoryFile] = []
    @State private var deleted: MemoryFile?
    @State private var asksDelete = false

    var body: some View {
        let assistant = engine.binding(assistant: id), value = assistant.wrappedValue, bank = value.memoryID
        Page("Memory") {
            Picker("Page", selection: $showsSettings.animation()) {
                Text("Manage Memory").tag(false)
                Text("Settings").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            if showsSettings { settings(assistant) } else {
                if value.memory { Section { DreamingCard(bank: bank) } }
                if files.isEmpty {
                    VStack(spacing: 6) {
                        Text("No memories yet").font(.headline)
                        Text(value.memory ? "The assistant will remember what you tell it as you chat. You can also tap + to add one" : "Memory is off for this assistant. Turn it on to let it remember what you tell it")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        if !value.memory { Button("Settings") { withAnimation { showsSettings = true } }.buttonStyle(.glass).buttonBorderShape(.capsule).padding(.top, 4) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                }
                ForEach(files.grouped, id: \.folder) { folder, files in
                    Section(Self.title(folder)) {
                        ForEach(files) { file in
                            NavigationLink(value: Route.memoryFile(bank: bank, path: file.path)) {
                                HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(file.title).font(.body.weight(.medium))
                                    if !file.description.isEmpty { Text(file.description).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                                    Text("Updated \(file.updatedAt.formatted(.relative(presentation: .named)))").font(.caption2).foregroundStyle(.tertiary)
                                }
                                Spacer(minLength: 0)
                                Menu("More options", systemImage: "ellipsis") {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        deleted = file
                                        asksDelete = true
                                    }
                                }
                                .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.small).foregroundStyle(.secondary).frame(width: 36, height: 44)
                                }
                            }
                            .swipeActions {
                                Button("Delete", systemImage: "trash") {
                                    deleted = file
                                    asksDelete = true
                                }
                                .tint(.red)
                            }
                        }
                    }
                }
            }
        }
        .toolbar { if !showsSettings { ToolbarItem(placement: .topBarTrailing) { Button("Add", systemImage: "plus") { app.path.append(.memoryFile(bank: bank, path: nil)) } } } }
        .confirmation("Confirm Delete", isPresented: $asksDelete, message: "\(deleted?.title ?? "") will be deleted.") {
            guard let deleted else { return }
            _ = try? engine.store.deleteMemory(bank, deleted.path)
            load(bank)
        }
        .onAppear { load(bank) }
        .onChange(of: engine.memory.status[bank]?.last) { load(bank) }
        .onChange(of: bank) { load(bank) }
        .task(id: bank) { await engine.memory.refresh(bank) }
    }

    private func load(_ bank: ID) { withAnimation { files = (try? engine.store.memories(bank)) ?? [] } }

    private static func title(_ folder: String) -> String {
        switch folder {
        case "/": "You"
        case "/topics": "Topics"
        case "/areas": "Areas"
        case "/people": "People"
        default: String(folder.dropFirst())
        }
    }

    @ViewBuilder private func settings(_ assistant: Binding<Assistant>) -> some View {
        let value = assistant.wrappedValue
        Section {
            SwitchRow("Memory", "When memory is enabled, the assistant remembers what you tell it and uses it in later conversations. Memories are organized once a chat pauses. The model has to support tool calls", isOn: assistant.memory)
            if value.memory {
                SwitchRow("Global Memory", "Use global shared memory instead of assistant-isolated memory. When enabled, all assistants share the same memory storage", isOn: assistant.sharedMemory)
                SwitchRow("Auto dream", "Turn chats into memories once they pause. When off, this only happens when you tap Dream now", isOn: assistant.autoMemory)
            }
        } footer: { if value.memory { Text("Memories are organized while the app is open.") } }
        Section { SwitchRow("Reference Recent Chats", "When enabled, allows the assistant to search past conversations for relevant information", isOn: assistant.recentChats) }
        Section {
            SwitchRow("Time Reminder", "Automatically inject time reminders before messages with large time gaps to help AI understand conversation intervals", isOn: assistant.timeReminder)
            if value.timeReminder {
                HStack {
                    RowLabel("Time reminder interval", "Insert a reminder when the message gap exceeds this interval. Always remind before the first user message.")
                    Spacer()
                    TextField("60", text: .number(Binding { value.timeReminderMinutes } set: { if let minutes = $0, minutes > 0 { assistant.wrappedValue.timeReminderMinutes = minutes } }))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 54)
                    Text("min").foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// What the consolidation is doing, and the button to start it
private struct DreamingCard: View {
    @Environment(Engine.self) private var engine
    let bank: ID

    var body: some View {
        let status = engine.memory.status[bank] ?? .init()
        HStack(spacing: 14) {
            IconCircle(symbol: "moon.stars")
            VStack(alignment: .leading, spacing: 3) {
                Text("Dreaming").font(.body.weight(.medium))
                Text(summary(status)).font(.footnote).foregroundStyle(status.last?.error != nil && !status.isRunning ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).lineLimit(4)
            }
            Spacer()
            if status.isRunning { ProgressView() } else {
                Button(status.last?.error == nil ? "Dream now" : "Retry") { engine.memory.organise(bank) }.buttonStyle(.glass).buttonBorderShape(.capsule).font(.footnote.weight(.medium))
            }
        }
        .padding(.vertical, 2)
    }

    private func summary(_ status: MemoryKeeper.Status) -> String {
        if status.isRunning { return "Dreaming…" }
        var lines: [String] = []
        if status.pendingTurns > 0 { lines.append("New turns waiting: \(status.pendingTurns)") }
        if let last = status.last {
            if let error = last.error { lines.append("Dreaming failed: \(error)") } else if last.changed.isEmpty, last.deleted.isEmpty { lines.append("Nothing new to remember") } else {
                let name = { (path: String) in MemoryFile(path: path, content: "").title }
                var parts: [String] = []
                if !last.changed.isEmpty { parts.append("Memory updated: \(last.changed.map(name).joined(separator: ", "))") }
                if !last.deleted.isEmpty { parts.append("removed \(last.deleted.map(name).joined(separator: ", "))") }
                lines.append(parts.joined(separator: "; "))
            }
        }
        return lines.isEmpty ? "Turns your chats into memories once they pause" : lines.joined(separator: "\n")
    }
}

/// Shows one memory; `path` is nil for a new one
struct MemoryFilePage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let bank: ID
    let path: String?
    @State private var file: MemoryFile?
    @State private var isEditing = false
    @State private var asksDelete = false
    @State private var newPath = "/topics/"
    @State private var title = ""
    @State private var summary = ""
    @State private var aliases = ""
    @State private var details = ""

    var body: some View {
        Page(isEditing ? (path == nil ? "New memory" : "Edit") : file?.title ?? "Memory", isInline: isEditing) {
            if isEditing { editor } else if let file { detail(file) } else { Text("This memory no longer exists").foregroundStyle(.secondary) }
        }
        .navigationBarBackButtonHidden(isEditing)
        .toolbar {
            if isEditing {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { if path == nil { dismiss() } else { withAnimation { isEditing = false } } } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark", action: save).disabled(details.isBlank && summary.isBlank) }
            } else if file != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Edit", systemImage: "pencil", action: edit)
                    Button("Delete", systemImage: "trash", role: .destructive) { asksDelete = true }
                }
            }
        }
        .confirmation("Confirm Delete", isPresented: $asksDelete, message: "\(file?.title ?? "") will be deleted.") {
            if let path { _ = try? engine.store.deleteMemory(bank, path) }
            dismiss()
        }
        .onAppear {
            if let path { file = try? engine.store.memory(bank, path) } else { isEditing = true }
        }
    }

    @ViewBuilder private func detail(_ file: MemoryFile) -> some View {
        Section {
            LabeledContent("Path", value: file.path)
            LabeledContent("Last updated", value: file.updatedAt.formatted(date: .abbreviated, time: .shortened))
        }
        if !file.description.isEmpty { Section("Summary") { Text(file.description).textSelection(.enabled) } }
        if !file.aliases.isEmpty { Section("Also known as") { FlowLayout(spacing: 6) { ForEach(file.aliases, id: \.self) { Chip(text: $0) } } } }
        if !file.body.isBlank { Section("Details") { MarkdownView(text: file.displayBody).textSelection(.enabled) } }
    }

    @ViewBuilder private var editor: some View {
        Section {
            if path == nil { FieldRow(title: "Path", prompt: "/topics/cooking.md", text: $newPath).plainInput() }
            FieldRow(title: "Title", text: $title)
            FieldRow(title: "Summary", axis: .vertical, text: $summary)
            FieldRow(title: "Also known as", prompt: "Names, separated by commas", text: $aliases)
        } header: { Text("Try not to edit memories by hand. Ask the AI in chat to remember or change things for you instead.").textCase(nil) }
        Section("Details") { TextField("Details", text: $details, axis: .vertical).lineLimit(8...40) }
    }

    private func edit() {
        guard let file else { return }
        (title, summary, aliases, details) = (file.title, file.description, file.aliases.joined(separator: ", "), file.body)
        withAnimation { isEditing = true }
    }

    private func save() {
        var wanted = newPath.trimmed
        if !wanted.hasSuffix(".md") { wanted += ".md" }
        guard let target = path ?? MemoryFile.normalize(wanted), !target.hasSuffix("/.md") else { return app.say("Enter a path such as /topics/cooking.md") }
        if path == nil, (try? engine.store.memory(bank, target)) != nil { return app.say("A memory already exists at this path") }
        let base = file ?? MemoryFile(path: target, content: "")
        let content = base.editing(title: title, description: summary, aliases: aliases.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }, body: details)
        do {
            switch try engine.store.writeMemory(bank, target, content) {
            case .saved(let new):
                if path == nil { return dismiss() }
                file = new
                withAnimation { isEditing = false }
            case .conflict: app.say("This memory was changed in the meantime")
            case .refused(let reason): app.say(reason)
            }
        } catch { app.say(error.localizedDescription) }
    }
}
