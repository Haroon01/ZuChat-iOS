import SwiftUI
import ZuChatCore

/// The files of all chats, newest first
struct FilesPage: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var files: [Files.Entry]?
    /// Files of private assistants, which are left out
    @State private var hidden = 0
    @State private var opened: Files.Entry?
    @State private var deleted: Files.Entry?
    @State private var asksDelete = false

    var body: some View {
        List {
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
            if hidden > 0 { Text("Files of private assistants are not listed here.").font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear) }
        }
        .overlay { if files == nil { ProgressView() } }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Files")
        .navigationBarTitleDisplayMode(.large)
        .task { await load() }
        .sheet(item: $opened) { QuickLook(url: $0.url, name: $0.url.lastPathComponent).ignoresSafeArea() }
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

    private func load() async {
        // Nor those of an assistant that is being deleted, which go by themselves
        let store = engine.store, hides = engine.settings.assistants.contains(where: \.isPrivate)
        let closed = engine.leavingIDs.union(engine.settings.assistants.filter(\.isPrivate).map(\.id))
        let (shown, left) = await Task.detached {
            let own = closed.isEmpty ? [] : (try? store.files(onlyOf: closed)) ?? [], all = store.files.list()
            let shown = all.filter { !own.contains($0.url.lastPathComponent) }.sorted { $0.date > $1.date }
            return (shown, all.count - shown.count)
        }.value
        (files, hidden) = (shown, hides ? left : 0)
    }
}
