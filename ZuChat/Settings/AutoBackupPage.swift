import SwiftUI
import ZuChatCore

struct AutoBackupPage: View {
    @Environment(AppModel.self) private var app
    @State private var chooses = false

    var body: some View {
        @Bindable var backups = app.backups
        let plan = backups.plan
        Page("Automatic Backup") {
            Section {
                SwitchRow("Back Up Automatically", isOn: Binding { plan.isOn } set: { on in
                    backups.plan.isOn = on
                    if on, plan.folder == nil { chooses = true } else if on { backups.check() }
                })
                .fileImporter(isPresented: $chooses, allowedContentTypes: [.folder], allowsMultipleSelection: false) { picked in
                    if let folder = try? picked.get().first { backups.choose(folder) }
                    if backups.plan.folder == nil { backups.plan.isOn = false }
                } onCancellation: { if backups.plan.folder == nil { backups.plan.isOn = false } }
            } footer: { Text("iOS does not let an app work at a set time. A backup that is due is made as soon as ZuChat is open.") }
            if plan.isOn {
                if let problem = plan.problem {
                    Section {
                        RowLabel("The Last Backup Failed", problem, symbol: "exclamationmark.triangle")
                        Button("Try Again") { Task { await backups.make() } }.disabled(backups.isWorking)
                    }
                }
                Section {
                    Button { chooses = true } label: { LabeledContent("Folder") { Text(plan.folderName ?? "Choose") }.contentShape(.rect) }.buttonStyle(.plain)
                    Picker("How Often", selection: $backups.plan.interval) {
                        ForEach(AutoBackup.Interval.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    SwitchRow("Include Files", isOn: $backups.plan.includesFiles)
                    LabeledContent("Last Backup") {
                        if backups.isWorking { ProgressView() } else { Text(plan.last?.formatted(date: .abbreviated, time: .shortened) ?? "Never") }
                    }
                } footer: { Text("Every backup holds your OpenRouter key and all chats, private ones too. Whoever can open the folder can read them. This also goes for a folder in iCloud Drive.") }
                Section {
                    SwitchRow("Delete Old Backups", isOn: $backups.plan.isRolling.animation())
                    if plan.isRolling {
                        SliderRow(
                            title: "Keep", value: Binding { Double(plan.keeps) } set: { backups.plan.keeps = Int($0) },
                            range: Double(AutoBackup.range.lowerBound)...Double(AutoBackup.range.upperBound), step: 1, format: { Int($0) == 1 ? "1 backup" : "\(Int($0)) backups" }
                        )
                    }
                } footer: { Text(keeping(plan)) }
            }
        }
        .animation(.smooth, value: plan.isOn)
        .animation(.smooth, value: plan.problem)
    }

    private func keeping(_ plan: AutoBackup) -> String {
        guard !plan.isRolling else { return "After each new backup the oldest ones are deleted. Only those that ZuChat made by itself in this folder are ever deleted, and no other file." }
        return "Every backup is kept, so the folder keeps growing." + (plan.size.map { " The last one takes \($0.formatted(.byteCount(style: .file)))." } ?? "")
    }
}

extension AutoBackup.Interval {
    var title: String {
        switch self {
        case .halfDay: "Every 12 Hours"
        case .day: "Every 24 Hours"
        case .week: "Weekly"
        case .month: "Monthly"
        }
    }
}

/// Shown in the drawer when an automatic backup failed
struct BackupProblemCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let problem: String

    var body: some View {
        Button { app.path.append(.autoBackup) } label: {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automatic Backup Failed").font(.subheadline.weight(.semibold))
                    Text(problem).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(12)
        .background(theme.card, in: .rect(cornerRadius: Corner.block))
    }
}
