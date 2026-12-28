import SwiftUI
import ZuChatCore

/// The files of all chats, newest first
struct FilesPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var files: [Files.Entry]?
    @State private var opened: Files.Entry?
    @State private var deleted: Files.Entry?
    @State private var asksDelete = false
    @State private var cleans = false
    @State private var asksDeleteAll = false
    @State private var isRebuilding = false

    var body: some View {
        List {
            chats
            Section("Files") {
            if files?.isEmpty == true { Text("No Files").foregroundStyle(.secondary).listRowBackground(theme.card) }
            ForEach(files ?? []) { file in
            Button { opened = file } label: {
                HStack(spacing: 14) {
                    if Files.mime(file.url.pathExtension).hasPrefix("image/") {
                        RemotePicture(url: file.name, side: 48) { theme.code }.frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 12))
                    } else {
                        Image(systemName: FileChip.symbol(Part(.document(url: file.name, name: "", mime: Files.mime(file.url.pathExtension))))).font(.title2).foregroundStyle(.secondary).frame(width: 48, height: 48).background(theme.code, in: .rect(cornerRadius: 12)).accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Text("\(file.bytes.formatted(.byteCount(style: .file))) · \(file.date.formatted(date: .abbreviated, time: .shortened))").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .listRowBackground(theme.card)
            .contextMenu { delete(file, role: .destructive) }
            // Without the role, which takes the row away before the question is answered
            .swipeActions { delete(file).tint(.red) }
            }
            }
        }
        .overlay { if files == nil { ProgressView() } }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Storage Management")
        .navigationBarTitleDisplayMode(.large)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Clean Up Files", systemImage: "trash.slash") { cleans = true }.disabled(files?.isEmpty != false) } }
        .task { await load() }
        .sheet(item: $opened) { QuickLook(url: $0.url, name: $0.url.lastPathComponent).ignoresSafeArea() }
        .sheet(isPresented: $cleans) {
            CleanSheet(files: files ?? []) { list in
                list.forEach { engine.store.files.delete($0.name) }
                app.confirm()
                Task { await load() }
            }
        }
        .confirmation("Delete This File?", isPresented: $asksDelete, message: "Messages that use it can no longer show it. This cannot be undone.") {
            guard let deleted else { return }
            engine.store.files.delete(deleted.name)
            withAnimation { files?.removeAll { $0 == deleted } }
        }
    }

    private func delete(_ file: Files.Entry, role: ButtonRole? = nil) -> some View {
        Button("Delete", systemImage: "trash", role: role) {
            deleted = file
            asksDelete = true
        }
    }

    private var chats: some View {
        Section("Chats") {
            Button {
                isRebuilding = true
                Task {
                    let store = engine.store
                    do {
                        try await Task.detached { try store.rebuildSearch() }.value
                        app.confirm()
                    } catch { app.say(error.localizedDescription) }
                    isRebuilding = false
                }
            } label: {
                HStack {
                    RowLabel("Rebuild Search Index", "Reads all messages again, if the search misses something")
                    if isRebuilding { Spacer(); ProgressView() }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isRebuilding)
            Button("Delete All Chats", role: .destructive) { asksDeleteAll = true }.disabled(ownChats.isEmpty)
                .confirmation(
                    "Delete All Chats?", isPresented: $asksDeleteAll,
                    message: "All chats with \(engine.settings.assistant.title) are deleted. For a few seconds you can bring them back from the sidebar."
                ) { app.remove(ownChats) }
        }
        .listRowBackground(theme.card)
    }

    private var ownChats: [ID] { engine.chats.filter { $0.assistantID == engine.settings.assistantID }.map(\.id) }

    private func load() async {
        let store = engine.store.files
        files = await Task.detached { store.list().sorted { $0.date > $1.date } }.value
    }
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
                    Button("Delete \(chosen.count) files (\(chosen.reduce(0) { $0 + $1.bytes }.formatted(.byteCount(style: .file))))", role: .destructive) {
                        dismiss()
                        onClean(chosen)
                    }
                    .disabled(chosen.isEmpty)
                }
            }
            .navigationTitle("Clean Up Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .scrollContentBackground(.hidden)
        .presentationDetents([.medium, .large])
    }
}
