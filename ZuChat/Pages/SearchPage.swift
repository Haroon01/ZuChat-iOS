import SwiftUI
import ZuChatCore

/// Searches the text of every message
struct SearchPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var searchesAll = false
    @State private var order = Store.SearchOrder.relevance
    @State private var results: [SearchResult]?
    @State private var asksRebuild = false
    @State private var isRebuilding = false
    @FocusState private var isFocused: Bool

    var body: some View {
        List {
            Section {
                HStack {
                    Picker("Assistants", selection: $searchesAll) {
                        Text("Current Assistant").tag(false)
                        Text("All Assistants").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Menu("Sort", systemImage: "arrow.up.arrow.down") {
                        Picker("Sort", selection: $order) {
                            Text("Relevance").tag(Store.SearchOrder.relevance)
                            Text("Newest first").tag(Store.SearchOrder.newest)
                            Text("Oldest first").tag(Store.SearchOrder.oldest)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .frame(width: 40)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            ForEach(results ?? []) { result in
                Button { Task { await app.open(result.chatID, at: result.messageID) } } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(result.title.nonBlank ?? "Untitled").font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text(result.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(highlighted(result.snippet)).font(.footnote).foregroundStyle(.secondary).lineLimit(4)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .listRowBackground(theme.card)
            }
        }
        .overlay {
            if isRebuilding { ProgressView("Rebuilding index…") } else if results?.isEmpty != false {
                ContentUnavailableView(results == nil ? "Enter keywords to find messages" : "No results", systemImage: "magnifyingglass")
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.page.ignoresSafeArea())
        .navigationTitle("Search Messages")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search message content...")
        .searchFocused($isFocused)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Rebuild Index", systemImage: "arrow.clockwise") { asksRebuild = true }.disabled(isRebuilding) } }
        .onAppear { if query.isEmpty { isFocused = true } }
        .task(id: "\(query) \(searchesAll) \(order)") {
            guard !query.isBlank else { return results = nil }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let store = engine.store, query = query, order = order, assistants = searchesAll ? nil : [engine.settings.assistantID]
            let found = await Task.detached { try? store.search(query, order: order, assistants: assistants) }.value
            if !Task.isCancelled { results = found ?? [] }
        }
        .confirmation(
            "Rebuild Message Index", isPresented: $asksRebuild, button: "Confirm", role: nil,
            message: "This will clear the existing index and re-scan all chat history. The more messages, the longer it takes. Continue?"
        ) {
            isRebuilding = true
            Task {
                let store = engine.store
                do { try await Task.detached { try store.rebuildSearch() }.value } catch { app.say(error.localizedDescription) }
                isRebuilding = false
            }
        }
    }

    /// The index puts [ ] around what was found
    private func highlighted(_ snippet: String) -> AttributedString {
        var result = AttributedString(), rest = Substring(snippet)
        while let start = rest.firstIndex(of: "["), let end = rest[start...].firstIndex(of: "]") {
            result += AttributedString(rest[..<start])
            var found = AttributedString(rest[rest.index(after: start)..<end])
            found.font = .footnote.bold()
            found.foregroundColor = theme.accent
            result += found
            rest = rest[rest.index(after: end)...]
        }
        return result + AttributedString(rest)
    }
}
