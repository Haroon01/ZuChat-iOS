import SwiftUI
import UniformTypeIdentifiers
import ZuChatCore

struct BackupPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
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
        @Bindable var engine = engine
        let last = engine.settings.backupReminder.lastBackup
        Page("Backup") {
            Section {
                Button("Back Up Now", action: export)
                Button("Restore a Backup") { opens = true }
                LabeledContent("Last Backup", value: last == 0 ? "Never" : Date(millis: last).formatted(date: .abbreviated, time: .shortened))
            } footer: { Text("A backup is one file, which you can keep where you like. Backups of ZuChat for Android can be restored too.") }
            Section { PageLink("Automatic Backup", value: app.backups.plan.isOn ? app.backups.problem == nil ? app.backups.plan.interval.title : "Failed" : "Off", .autoBackup) }
            Section {
                SwitchRow("Include Chats", isOn: $includesChats)
                SwitchRow("Include Files", isOn: $includesFiles)
            } footer: { Text("Settings are always in it, with your key, and the chats of private assistants are like any others. Keep the file somewhere private.") }
            Section {
                SwitchRow("Remind Me", isOn: $engine.settings.backupReminder.enabled.animation())
                if engine.settings.backupReminder.enabled {
                    SliderRow(
                        title: "Every", value: Binding { Double(engine.settings.backupReminder.days) } set: { engine.settings.backupReminder.days = Int($0) },
                        range: 1...30, step: 1, format: { Int($0) == 1 ? "1 day" : "\(Int($0)) days" }
                    )
                }
            } footer: { Text("The reminder is shown over the list of chats.") }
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
        .confirmation("Restore This Backup?", isPresented: $asksRestore, button: "Restore", message: "It replaces the settings and chats in the app.") { if let chosen { restore(chosen) } }
        .alert("Backup Restored", isPresented: Binding { result != nil } set: { if !$0 { result = nil } }) { Button("OK") {} } message: { Text(result ?? "") }
    }

    private func export() {
        let store = engine.store, contents = Store.BackupContents(chats: includesChats, files: includesFiles), launches = app.launches
        engine.saveAll()
        let settings = engine.settings
        work = "Exporting…"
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
        work = "Importing…"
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
    @Environment(\.theme) private var theme
    let days: Int?
    let onDismiss: () -> Void

    /// Whether it is time, and for how many days there was none; nil if there never was one
    static func isDue(_ reminder: BackupReminder) -> (Bool, days: Int?) {
        let days = Int((Date.now.millis - reminder.lastBackup) / 86_400_000)
        return (reminder.enabled && days >= Int(reminder.days), reminder.lastBackup == 0 ? nil : days)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { app.path.append(.backup) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.badge.timemachine").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Backup Reminder").font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent)
                        Text(days.map { "Last backup \($0) days ago" } ?? "Never backed up").font(.footnote)
                    }
                    Spacer()
                }
                .contentShape(.rect)
            }
            Button("Dismiss", systemImage: "xmark", action: onDismiss).labelStyle(.iconOnly).font(.footnote.weight(.semibold)).frame(width: 32, height: 32).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(12)
        .background(theme.card, in: .rect(cornerRadius: Corner.block))
    }
}
