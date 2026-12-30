import SwiftUI
import ZuChatCore

struct StoragePage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @State private var files: [Files.Entry]?
    @State private var cleans = false
    @State private var asksDeleteAll = false
    @State private var isRebuilding = false

    var body: some View {
        Page("Storage") {
            Section { PageLink("Files", value: files.map { $0.isEmpty ? "None" : "\($0.count), \($0.size)" }, .files) } footer: { Text("Pictures and other files of all chats.") }
            Section {
                Button("Clean Up Old Files") { cleans = true }.disabled(files?.isEmpty != false)
                Button(action: rebuild) {
                    HStack {
                        Text("Rebuild Search Index")
                        if isRebuilding { Spacer(); ProgressView() }
                    }
                }
                .disabled(isRebuilding)
            } footer: { Text("Rebuilding reads all messages again, if the search misses something.") }
            Section {
                Button("Delete All Chats", role: .destructive) { asksDeleteAll = true }.disabled(ownChats.isEmpty)
            } footer: { Text("Those with \(engine.settings.assistant.title), the assistant in use.") }
        }
        .task { await load() }
        .sheet(isPresented: $cleans) {
            CleanSheet(files: files ?? []) { list in
                list.forEach { engine.store.files.delete($0.name) }
                app.confirm()
                Task { await load() }
            }
        }
        .confirmation(
            "Delete All Chats?", isPresented: $asksDeleteAll,
            message: "All chats with \(engine.settings.assistant.title) are deleted. For a few seconds you can bring them back from the sidebar."
        ) { app.remove(ownChats) }
    }

    private var ownChats: [ID] { engine.chats.filter { $0.assistantID == engine.settings.assistantID }.map(\.id) }

    private func rebuild() {
        isRebuilding = true
        Task {
            let store = engine.store
            do {
                try await Task.detached { try store.rebuildSearch() }.value
                app.confirm()
            } catch { app.say(error.localizedDescription) }
            isRebuilding = false
        }
    }

    private func load() async {
        let store = engine.store.files
        files = await Task.detached { store.list() }.value
    }
}

private extension [Files.Entry] {
    var size: String { reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file)) }
}

private struct CleanSheet: View {
    @Environment(\.dismiss) private var dismiss
    let files: [Files.Entry]
    let onClean: ([Files.Entry]) -> Void
    @State private var days: Int? = 30

    var body: some View {
        let chosen = files.filter { file in days.map { file.date < Date.now.addingTimeInterval(-Double($0) * 86400) } ?? true }
        NavigationStack {
            Form {
                Section {
                    Picker("Range", selection: $days) {
                        ForEach([7, 30, 90, 180], id: \.self) { Text("Older than \($0) days").tag(Int?.some($0)) }
                        Text("All files").tag(Int?.none)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } footer: { Text("Messages that use these files can no longer show them.") }
                Section {
                    Button("Delete \(chosen.count) files (\(chosen.size))", role: .destructive) {
                        dismiss()
                        onClean(chosen)
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .navigationTitle("Clean Up Old Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .scrollContentBackground(.hidden)
        .presentationDetents([.medium, .large])
    }
}
