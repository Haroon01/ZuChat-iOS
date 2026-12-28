import SwiftUI
import UniformTypeIdentifiers
import ZuChatCore

struct BackupPage: View {
    private enum Tab { case local, reminder }
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @State private var tab = Tab.local
    @State private var includesChats = true
    @State private var includesFiles = true
    @State private var work: String?
    @State private var backup: URL?
    @State private var saves = false
    @State private var opens = false
    @State private var chosen: URL?
    @State private var asksRestore = false
    @State private var result: String?

    var body: some View {
        Page("Backup and Restore") {
            Picker("Page", selection: $tab.animation()) {
                Text("Local").tag(Tab.local)
                Text("Reminder").tag(Tab.reminder)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            switch tab {
            case .local: local
            case .reminder: reminder
            }
        }
        .disabled(work != nil)
        .overlay { if let work { ProgressView(work).padding(28).glassEffect(.regular, in: .rect(cornerRadius: 26)) } }
        .fileMover(isPresented: $saves, file: backup) { moved in
            if case .success = moved {
                engine.settings.backupReminder.lastBackup = Date.now.millis
                app.confirm()
            }
            clear()
        } onCancellation: { clear() }
        .fileImporter(isPresented: $opens, allowedContentTypes: [.zip]) { picked in
            guard let url = try? picked.get() else { return }
            chosen = url
            // The importer has to close before the question can open
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                asksRestore = true
            }
        }
        .confirmation("Import from File", isPresented: $asksRestore, button: "Confirm", message: "Importing a backup will overwrite app data. Continue?") { if let chosen { restore(chosen) } }
        .alert("Restore successful", isPresented: Binding { result != nil } set: { if !$0 { result = nil } }) { Button("OK") {} } message: { Text(result ?? "") }
    }

    @ViewBuilder private var local: some View {
        Section {
            SwitchRow("Chat Records", isOn: $includesChats)
            SwitchRow("Files", isOn: $includesFiles)
        } footer: { Text("Settings are always included, with your API keys. Keep the file somewhere private.") }
        Section {
            Button(action: export) { RowLabel("Export to File", "Export app data to a file", symbol: "square.and.arrow.up") }
            Button { opens = true } label: { RowLabel("Import from File", "Import a backup of this app or of ZuChat for Android", symbol: "square.and.arrow.down") }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var reminder: some View {
        @Bindable var engine = engine
        let last = engine.settings.backupReminder.lastBackup
        Section {
            SwitchRow("Enable Backup Reminder", isOn: $engine.settings.backupReminder.enabled)
            if engine.settings.backupReminder.enabled {
                SliderRow(
                    title: "Reminder Interval", value: Binding { Double(engine.settings.backupReminder.days) } set: { engine.settings.backupReminder.days = Int($0) },
                    range: 1...30, step: 1, format: { "\(Int($0)) days" }
                )
            }
        } footer: {
            Text(last == 0 ? "No backup time recorded" : "Last backup: \(Date(millis: last).formatted(date: .long, time: .shortened))")
        }
    }

    private func export() {
        let store = engine.store, contents = Store.BackupContents(chats: includesChats, files: includesFiles), launches = app.launches
        engine.saveAll()
        let settings = engine.settings
        work = "Exporting..."
        Task {
            do {
                backup = try await Task.detached { try store.createBackup(contents, settings: settings, launches: launches) }.value
                saves = true
            } catch { app.say("The backup could not be made: \(error.localizedDescription)") }
            work = nil
        }
    }

    private func clear() {
        if let backup { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        backup = nil
    }

    private func restore(_ url: URL) {
        work = "Importing..."
        Task {
            let isOpen = url.startAccessingSecurityScopedResource()
            defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
            do {
                let restored = try await engine.restore(url, .init(chats: includesChats, files: includesFiles))
                app.restored(restored.launches)
                result = "\(restored.chats) chats, \(restored.messages) messages and \(restored.files) files"
            } catch { app.say("The backup could not be restored: \(error.localizedDescription)") }
            work = nil
        }
    }
}

/// Shown in the drawer when the last backup is too long ago
struct BackupCard: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var isDismissed = false

    var body: some View {
        let reminder = engine.settings.backupReminder
        let days = (Date.now.millis - reminder.lastBackup) / 86_400_000
        if reminder.enabled, days >= reminder.days, !isDismissed {
            HStack(spacing: 10) {
                Button { app.path.append(.backup) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "externaldrive.badge.timemachine").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Backup Reminder").font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                            Text(reminder.lastBackup == 0 ? "Never backed up" : "Last backup \(days) days ago").font(.footnote)
                        }
                        Spacer()
                    }
                    .contentShape(.rect)
                }
                Button("Dismiss", systemImage: "xmark") { withAnimation { isDismissed = true } }.labelStyle(.iconOnly).font(.footnote.weight(.semibold)).frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .padding(12)
            .glassEffect(theme.glass.interactive(), in: .rect(cornerRadius: Corner.block))
        }
    }
}
