import SwiftUI
import UniformTypeIdentifiers
import ZuChatCore

/// Opens after a crash, without anything that could crash again
struct SafeModeView: View {
    let report: String
    let onEnter: () -> Void
    @State private var store: Store?
    @State private var settings = ZuChatCore.Settings()
    @State private var message: String?
    @State private var isWorking = false
    @State private var backup: URL?
    @State private var saves = false
    @State private var opens = false
    @State private var chosen: URL?
    @State private var asksRestore = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("The app crashed on the last launch.")
                    Button("Enter App", systemImage: "arrow.right.circle.fill", action: onEnter).fontWeight(.semibold)
                }
                Section("Assistants") {
                    Picker("Switch Assistant", selection: Binding { settings.assistantID } set: { id in
                        settings.assistantID = id
                        do { try store?.save(settings) } catch { message = error.localizedDescription }
                    }) { ForEach(settings.assistants) { Text($0.title).tag($0.id) } }
                }
                Section("Data Backup") {
                    Button("Export to File", systemImage: "square.and.arrow.up", action: export)
                    Button("Import from File", systemImage: "square.and.arrow.down") { opens = true }
                }
                .disabled(store == nil || isWorking)
                if let message { Section { Text(message).foregroundStyle(.secondary) } }
                Section {
                    Text(report).font(.caption.monospaced()).textSelection(.enabled)
                    Button("Copy", systemImage: "square.on.square") { UIPasteboard.general.string = report }
                } header: { Text("Crash Report") } footer: { Text("You can copy the error details and pass them on to have the fault fixed.") }
            }
            .navigationTitle("Safe Mode")
        }
        .onAppear {
            do {
                let store = try Store(Launch.folder)
                self.store = store
                settings = try store.loadSettings()
            } catch { message = error.localizedDescription }
        }
        .fileMover(isPresented: $saves, file: backup) { if case .success = $0 { message = "Backup successful" } }
        .fileImporter(isPresented: $opens, allowedContentTypes: [.zip]) { picked in
            guard let url = try? picked.get() else { return }
            chosen = url
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                asksRestore = true
            }
        }
        .confirmation("Import from File", isPresented: $asksRestore, button: "Confirm", message: "Importing a backup will overwrite app data. Continue?") { if let chosen { restore(chosen) } }
    }

    private func export() {
        guard let store else { return }
        let settings = settings, launches = UserDefaults.standard.integer(forKey: "launches")
        work {
            backup = try await Task.detached { try store.createBackup(.init(), settings: settings, launches: launches) }.value
            saves = true
        }
    }

    private func restore(_ url: URL) {
        guard let store else { return }
        let settings = settings
        work {
            let isOpen = url.startAccessingSecurityScopedResource()
            defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
            let restored = try await Task.detached { try store.restore(url, .init(), keeping: settings) }.value
            if let new = restored.settings { self.settings = new }
            message = "Restore successful: \(restored.chats) chats"
        }
    }

    private func work(_ job: @escaping () async throws -> Void) {
        isWorking = true
        message = "Working…"
        Task {
            do {
                try await job()
                if message == "Working…" { message = nil }
            } catch { message = error.localizedDescription }
            isWorking = false
        }
    }
}
