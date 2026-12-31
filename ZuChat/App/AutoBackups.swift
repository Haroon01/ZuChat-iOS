import SwiftUI
import ZuChatCore

/// Makes the automatic backups. iOS runs no app at a set time, so one that is due is made as soon as the app is open.
@MainActor @Observable final class AutoBackups {
    var plan: AutoBackup { didSet { if plan != oldValue { save() } } }
    private(set) var isWorking = false
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var waiting: Task<Void, Never>?

    private static var url: URL { Launch.folder.appending(path: CommandLine.arguments.contains("--demo") ? "demo-autobackup.json" : "autobackup.json") }

    init(_ engine: Engine) {
        self.engine = engine
        plan = (try? JSONDecoder().decode(AutoBackup.self, from: Data(contentsOf: Self.url))) ?? AutoBackup()
        #if DEBUG
        prepareDemo()
        #endif
    }

    private func save() {
        try? FileManager.default.createDirectory(at: Launch.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(plan).write(to: Self.url, options: .atomic)
    }

    /// Something the user has to do before there can be another backup
    var problem: String? { plan.isOn ? plan.problem : nil }

    /// Makes a backup if one is due. A moment later, so that the start of the app does not wait for it.
    func check() {
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(2))
            // While a reply is written, the chat with it would be in the backup only by half
            while engine.sessions.values.contains(where: \.isRunning) {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(3))
            }
            if !Task.isCancelled, plan.isDue() { await make() }
        }
    }

    func choose(_ folder: URL) {
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        do {
            var isStale = false
            let old = plan.folder.flatMap { try? URL(resolvingBookmarkData: $0, bookmarkDataIsStale: &isStale) }
            plan.choose(try folder.bookmarkData(), name: FileManager.default.displayName(atPath: folder.path), isSame: old?.standardizedFileURL == folder.standardizedFileURL)
            check()
        } catch { plan.problem = "The folder cannot be used: \(error.localizedDescription)" }
    }

    func make() async {
        guard !isWorking, let bookmark = plan.folder else { return }
        isWorking = true
        defer { isWorking = false }
        // Goes on for a while when the app is left in the middle of it
        let time = UIApplication.shared.beginBackgroundTask()
        defer { UIApplication.shared.endBackgroundTask(time) }
        engine.saveAll()
        let store = engine.store, settings = engine.settings, launches = UserDefaults.standard.integer(forKey: "launches"), old = plan
        do {
            let (new, link) = try await Task.detached { try Self.write(store, settings, launches, old, bookmark) }.value
            // What was changed on the page in the meantime stays
            guard plan.folder == bookmark else { return }
            let choices = plan
            plan = new
            (plan.isOn, plan.interval, plan.includesFiles, plan.isRolling, plan.keeps) = (choices.isOn, choices.interval, choices.includesFiles, choices.isRolling, choices.keeps)
            if let link { plan.folder = link }
            engine.settings.backupReminder.lastBackup = Date.now.millis
        } catch { if plan.folder == bookmark { plan.problem = error.localizedDescription } }
    }

    nonisolated private static func write(_ store: Store, _ settings: ZuChatCore.Settings, _ launches: Int, _ old: AutoBackup, _ bookmark: Data) throws -> (AutoBackup, Data?) {
        var plan = old, isStale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale) else { throw APIError("The folder for backups is not there any more. Choose it again.") }
        let isOpen = folder.startAccessingSecurityScopedResource()
        defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
        let archive = try store.createBackup(.init(chats: true, files: plan.includesFiles), settings: settings, launches: launches)
        defer { try? FileManager.default.removeItem(at: archive.deletingLastPathComponent()) }
        // iCloud Drive and other apps that hold the folder are told about it
        var problem: NSError?, result: Result<Void, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: .forMerging, error: &problem) { folder in result = Result { try plan.add(archive, to: folder) } }
        if let problem { throw problem }
        try result?.get()
        return (plan, isStale ? try? folder.bookmarkData() : nil)
    }

    #if DEBUG
    /// The tests cannot choose a folder in the panel of iOS
    private func prepareDemo() {
        let arguments = CommandLine.arguments
        guard arguments.contains("--demo"), !arguments.contains("--keep") else { return }
        plan = AutoBackup()
        guard arguments.contains("--autobackup"), let out = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        let folder = URL(filePath: out).appending(path: "backups")
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        plan.isOn = true
        if let link = try? folder.bookmarkData() { plan.choose(link, name: "backups") }
        if arguments.contains("--gone") { try? FileManager.default.removeItem(at: folder) }
    }
    #endif
}
