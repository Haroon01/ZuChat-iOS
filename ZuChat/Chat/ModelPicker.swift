import SwiftUI
import ZuChatCore

/// What can be chosen beside the models, such as the one that is used elsewhere
struct ModelChoice: Identifiable {
    let title: String
    let detail: String?
    /// Its icon is a symbol or that of a model
    var symbol: String?
    var slug: String?
    let isSelected: Bool
    var isEnabled = true
    let select: () -> Void
    var id: String { title }
}

struct ModelPicker: View {
    @Environment(\.closePanel) private var close
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let selected: ID?
    /// Without one there is no row for it
    let thinking: Binding<ReasoningLevel>?
    var choices: [ModelChoice] = []
    let onSelect: (Model) -> Void
    @State private var query = ""
    /// The folders that are open. Each time the panel opens they are all closed.
    @State private var opened: Set<String> = []
    @State private var problem: String?

    var body: some View {
        // Compared by OpenRouter's id, as models saved by older versions have ids of their own
        let model = engine.model(selected), chosen = choices.contains(where: \.isSelected) ? nil : model, favourites = favourites, starred = Set(favourites.map(\.slug)), (folders, others) = sorted
        List {
            if engine.settings.apiKey.isBlank {
                Button {
                    close()
                    app.path.append(.openRouter)
                } label: { RowLabel("Add a Key", "ZuChat needs a key of OpenRouter before you can chat", symbol: "key").contentShape(.rect) }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if query.isBlank, let thinking {
                Group {
                    if model?.can(.reasoning) == false || choices.contains(where: { $0.isSelected && $0.slug == nil }) {
                        LabeledContent("Thinking", value: "Not for this model").foregroundStyle(.secondary)
                    } else { ThinkingPicker(level: thinking).pickerStyle(.menu).tint(.secondary) }
                }
                .frame(minHeight: 40)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            if query.isBlank { ForEach(choices) { choice($0) } }
            if !favourites.isEmpty, query.isBlank {
                Group {
                    header("Favourites", id: "favourites", items: favourites.map { .init(model: $0) }, chosen?.slug) {
                        Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(.yellow)
                    }
                    if opened.contains("favourites") {
                        ForEach(favourites) { model in
                            // Its own id, as the model is also listed under its company
                            row(.init(model: model), chosen?.slug, starred).id("favourite \(model.id)")
                        }
                        .onMove { from, to in
                            var ids = favourites.map(\.id)
                            ids.move(fromOffsets: from, toOffset: to)
                            engine.settings.favourites = ids + engine.settings.favourites.filter { !ids.contains($0) }
                        }
                    }
                }
            }
            ForEach(folders) { folder in
                header(folder.name, id: folder.id, items: folder.items, chosen?.slug) {
                    // Some companies are only known by their models
                    ModelIcon(name: [folder.key, folder.items[0].model.slug].first { ModelIcon.icon($0) != nil } ?? folder.name, size: 26)
                }
                if !query.isBlank || opened.contains(folder.id) { ForEach(folder.items) { row($0, chosen?.slug, starred) } }
            }
            ForEach(others) { row($0, chosen?.slug, starred) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .autocorrectionDisabled()
        .overlay {
            if engine.models.isEmpty { missing } else if !query.isBlank, folders.isEmpty, others.isEmpty { ContentUnavailableView.search(text: query) }
        }
        // The list goes on under it
        .safeAreaBar(edge: .top) {
            VStack(spacing: 0) {
                PanelTitle("Select Model")
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) { BalanceText().padding(.trailing, 20) }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search", text: $query)
                    if !query.isEmpty { Button("Clear", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(.quaternary, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }
            .padding(.top, 26)
        }
        .task {
            if engine.models.isEmpty { await load() }
            if let chosen = engine.model(selected) { engine.uptime.appeared(chosen) }
        }
    }

    /// Only those that can be chosen. The others stay in the settings, in case OpenRouter brings them back.
    private var favourites: [Model] { engine.settings.favourites.compactMap(engine.model).filter { !$0.isGone } }

    /// The models that are searched for, by company
    private var sorted: (folders: [ModelFolder], others: [ModelFolder.Item]) {
        let (folders, others) = (engine.models.folders, engine.models.others)
        guard !query.isBlank else { return (folders, others) }
        let found = folders.map { folder in
            var folder = folder
            folder.items = ModelFolder.matching(query, folder.items, in: folder.name)
            return folder
        }
        return (found.filter { !$0.items.isEmpty }, ModelFolder.matching(query, others))
    }

    /// Before the list was loaded for the first time
    @ViewBuilder private var missing: some View {
        if let problem, !engine.isCheckingModels {
            ContentUnavailableView {
                Label("No Models", systemImage: "wifi.exclamationmark")
            } description: { Text(problem) } actions: { Button("Try Again") { Task { await load() } } }
        } else { ProgressView() }
    }

    private func load() async {
        do { try await engine.checkModels(now: true) } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }

    private func choice(_ choice: ModelChoice) -> some View {
        Button {
            choice.select()
            close()
        } label: {
            HStack(spacing: 12) {
                Group { if let slug = choice.slug { ModelIcon(name: slug, size: 28) } else if let symbol = choice.symbol { Image(systemName: symbol).font(.title3) } }
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.title).font(.body.weight(.medium))
                    if let detail = choice.detail { Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(choice.isEnabled ? .primary : .secondary)
            .frame(minHeight: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!choice.isEnabled)
        .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
        .listRowBackground(background(choice.isSelected))
        .listRowSeparator(.hidden)
    }

    /// Marks the chosen one
    private func background(_ isSelected: Bool) -> some View { RoundedRectangle(cornerRadius: Corner.block).fill(Color.primary.opacity(isSelected ? 0.1 : 0)).padding(.horizontal, 8) }

    private func header(_ name: String, id: String, items: [ModelFolder.Item], _ chosen: String?, @ViewBuilder icon: () -> some View) -> some View {
        let isOpen = !query.isBlank || opened.contains(id)
        return Button {
            guard query.isBlank else { return }
            withAnimation(.snappy) { _ = isOpen ? opened.remove(id) : opened.insert(id).memberAfterInsert }
        } label: {
            HStack(spacing: 12) {
                icon().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    // Says where the model in use is
                    if !isOpen, let item = items.first(where: { $0.model.slug == chosen }) { Text(item.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Text("\(items.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .frame(minHeight: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityLabel(name)
        .accessibilityValue(isOpen ? "Open" : "Closed")
    }

    private func row(_ item: ModelFolder.Item, _ chosen: String?, _ starred: Set<String>) -> some View {
        let slug = item.model.slug, isFavourite = starred.contains(slug)
        return ModelRow(item: item, isSelected: slug == chosen, isFavourite: isFavourite) {
            onSelect(item.model)
            close()
        } onStar: {
            // Worked out first, as the settings cannot be read while they change
            let same = Set(engine.settings.favourites.filter { engine.model($0)?.slug == slug })
            withAnimation { if isFavourite { engine.settings.favourites.removeAll { same.contains($0) } } else { engine.settings.favourites.append(item.model.id) } }
        }
        .listRowBackground(background(slug == chosen))
        .listRowSeparator(.hidden)
    }
}

/// One model. Apart, so that only this row is drawn again when it goes offline.
private struct ModelRow: View {
    @Environment(Engine.self) private var engine
    let item: ModelFolder.Item
    let isSelected: Bool
    let isFavourite: Bool
    let onSelect: () -> Void
    let onStar: () -> Void

    var body: some View {
        let isOffline = engine.uptime.isOffline(item.model)
        HStack(spacing: 12) {
            Button(action: onSelect) { ModelLabel(item: item, isOffline: isOffline).contentShape(.rect) }
                .buttonStyle(.plain)
                .disabled(isOffline)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            Button("Favourite", systemImage: isFavourite ? "star.fill" : "star", action: onStar)
                .labelStyle(.iconOnly)
                // Hundreds of pieces of glass would slow the list down
                .buttonStyle(.borderless)
                .foregroundStyle(isFavourite ? .yellow : .secondary)
        }
        .onAppear { engine.uptime.appeared(item.model) }
        .onDisappear { engine.uptime.disappeared(item.model) }
    }
}

private struct ModelLabel: View {
    let item: ModelFolder.Item
    let isOffline: Bool

    var body: some View {
        let model = item.model
        HStack(spacing: 12) {
            ModelIcon(name: model.slug, size: 28).grayscale(isOffline ? 1 : 0).opacity(isOffline ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).font(.body.weight(.medium)).lineLimit(2).foregroundStyle(isOffline ? .secondary : .primary)
                if isOffline { Text("Offline").font(.footnote).foregroundStyle(.secondary) } else {
                    HStack(spacing: 5) {
                        HStack(spacing: 3) {
                            symbols(model.input)
                            Image(systemName: "chevron.right").font(.system(size: 7, weight: .bold))
                            symbols(model.output)
                        }
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .foregroundStyle(.green)
                        .background(.green.opacity(0.15), in: .capsule)
                        if model.can(.tool) { Badge(text: "", symbol: "wrench.and.screwdriver", color: .orange).accessibilityLabel("Tools") }
                        if model.can(.reasoning) { Badge(text: "", symbol: "lightbulb", color: .indigo).accessibilityLabel("Reasoning") }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func symbols(_ kinds: [Modality]) -> some View {
        ForEach(kinds, id: \.self) { Image(systemName: $0 == .text ? "text.alignleft" : "photo").accessibilityLabel($0 == .text ? "Text" : "Image") }
    }
}
