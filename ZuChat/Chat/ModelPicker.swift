import SwiftUI
import ZuChatCore

struct ModelPicker: View {
    @Environment(\.closePanel) private var close
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let selected: ID?
    let onSelect: (Model) -> Void
    @State private var query = ""
    @AppStorage("collapsedProviders") private var collapsed = ""
    /// The folders that are open. Each time the panel opens they are all closed.
    @State private var opened: Set<String> = []

    var body: some View {
        let providers = engine.settings.providers.filter { $0.enabled && $0.models.contains { $0.type == .chat } }
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                PanelTitle("Select Model")
                    .frame(maxWidth: .infinity)
                    // It has no heading of its own when there is just one
                    .overlay(alignment: .trailing) { if providers.count == 1 { QuotaText(provider: providers[0]).padding(.trailing, 20) } }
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
                List {
                    if providers.isEmpty { Text("No providers yet. Add one in Settings.").foregroundStyle(.secondary) }
                    let favourites = engine.settings.favourites.compactMap(engine.settings.model)
                    if !favourites.isEmpty, query.isBlank {
                        Section {
                            if opened.contains("favourites") {
                                ForEach(favourites) { model in
                                    // Its own id, as the model is also listed under its company
                                    row(.init(model: model, title: ModelName(model)?.title ?? model.title)).id("favourite \(model.id)")
                                }
                                .onMove { engine.settings.favourites.move(fromOffsets: $0, toOffset: $1) }
                            }
                        } header: {
                            folderHeader("Favourites", id: "favourites", items: favourites.map { .init(model: $0, title: ModelName($0)?.title ?? $0.title) }) {
                                Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(.yellow)
                            }
                        }
                    }
                    ForEach(providers) { provider in
                        let (folders, others) = sorted(provider)
                        if providers.count == 1 {
                            ForEach(folders) { folder in
                                Section { if isOpen(folder, provider) { ForEach(folder.items) { row($0) } } } header: { header(folder, provider) }
                            }
                            if !others.isEmpty { Section { ForEach(others) { row($0) } } }
                        } else if !folders.isEmpty || !others.isEmpty {
                            Section {
                                if !isCollapsed(provider) {
                                    ForEach(folders) { folder in
                                        header(folder, provider).listRowSeparator(.hidden)
                                        if isOpen(folder, provider) { ForEach(folder.items) { row($0) } }
                                    }
                                    ForEach(others) { row($0) }
                                }
                            } header: { header(provider) }
                                .id(provider.id)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
                .frame(maxHeight: 520)
                .autocorrectionDisabled()
                .safeAreaInset(edge: .bottom) {
                    if providers.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(providers) { provider in
                                    Button { withAnimation { reader.scrollTo(provider.id, anchor: .top) } } label: {
                                        HStack(spacing: 6) { ModelIcon(name: provider.name, size: 16); Text(provider.name) }
                                            .font(.subheadline.weight(.medium))
                                    }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
        }
    }

    private func isCollapsed(_ provider: Provider) -> Bool { query.isBlank && collapsed.contains(provider.id) }

    /// The models that are searched for, by company
    private func sorted(_ provider: Provider) -> (folders: [ModelFolder], others: [ModelFolder.Item]) {
        let (folders, others) = ModelFolder.sort(provider.models.filter { $0.type == .chat })
        guard !query.isBlank else { return (folders, others) }
        let found = folders.map { folder in
            var folder = folder
            folder.items = ModelFolder.matching(query, folder.items, in: folder.name)
            return folder
        }
        return (found.filter { !$0.items.isEmpty }, ModelFolder.matching(query, others))
    }

    private func isOpen(_ folder: ModelFolder, _ provider: Provider) -> Bool { !query.isBlank || opened.contains("\(provider.id) \(folder.id)") }

    private func header(_ folder: ModelFolder, _ provider: Provider) -> some View {
        folderHeader(folder.name, id: "\(provider.id) \(folder.id)", items: folder.items) {
            // Some companies are only known by their models
            ModelIcon(name: [folder.key, folder.items[0].model.slug].first { ModelIcon.icon($0) != nil } ?? folder.name, size: 26)
        }
    }

    private func folderHeader(_ name: String, id: String, items: [ModelFolder.Item], @ViewBuilder icon: () -> some View) -> some View {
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
                    if !isOpen, let item = items.first(where: { $0.id == selected }) { Text(item.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Text("\(items.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .frame(minHeight: 40)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .listRowBackground(Color.clear)
        .accessibilityLabel(name)
        .accessibilityValue(isOpen ? "Open" : "Closed")
    }

    private func header(_ provider: Provider) -> some View {
        Button {
            withAnimation(.snappy) {
                collapsed = collapsed.contains(provider.id) ? collapsed.replacingOccurrences(of: "\(provider.id),", with: "") : collapsed + "\(provider.id),"
            }
        } label: {
            HStack {
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).rotationEffect(.degrees(isCollapsed(provider) ? 0 : 90))
                Text(provider.name)
                Spacer()
                QuotaText(provider: provider)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .listRowBackground(Color.clear)
    }

    private func row(_ item: ModelFolder.Item) -> some View {
        let model = item.model
        let isFavourite = engine.settings.favourites.contains(model.id)
        return HStack(spacing: 12) {
            Button {
                onSelect(model)
                close()
            } label: { ModelLabel(model: model, title: item.title).contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.id == selected ? .isSelected : [])
            Button("Favourite", systemImage: isFavourite ? "star.fill" : "star") {
                withAnimation { if isFavourite { engine.settings.favourites.removeAll { $0 == model.id } } else { engine.settings.favourites.append(model.id) } }
            }
            .labelStyle(.iconOnly)
            // Hundreds of pieces of glass would slow the list down
            .buttonStyle(.borderless)
            .foregroundStyle(isFavourite ? .yellow : .secondary)
        }
        .listRowBackground(model.id == selected ? AnyView(RoundedRectangle(cornerRadius: Corner.block).fill(Color.primary.opacity(0.1)).padding(.horizontal, 8)) : AnyView(Color.clear))
        .listRowSeparator(.hidden)
        .contextMenu {
            Button("Provider Settings", systemImage: "gearshape") {
                guard let provider = engine.settings.provider(of: model) else { return }
                close()
                app.path.append(.provider(provider.id))
            }
        }
    }
}

struct ModelLabel: View {
    let model: Model
    /// The clean name, where it stands under its company
    var title: String?

    var body: some View {
        HStack(spacing: 12) {
            ModelIcon(name: model.slug, size: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(title ?? model.title).font(.body.weight(.medium)).lineLimit(2)
                HStack(spacing: 5) {
                    Badge(text: model.type == .chat ? "Chat" : "Embedding")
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
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private func symbols(_ kinds: [Modality]) -> some View {
        ForEach(kinds, id: \.self) { Image(systemName: $0 == .text ? "text.alignleft" : "photo").accessibilityLabel($0 == .text ? "Text" : "Image") }
    }
}

/// The balance of a provider, asked for at most every two minutes
struct QuotaText: View {
    @Environment(Engine.self) private var engine
    let provider: Provider
    @State private var text: String?

    private static var known: [String: (Date, String)] = [:]

    var body: some View {
        if provider.quota.enabled, !provider.apiKey.isEmpty {
            HStack(spacing: 4) { Image(systemName: "creditcard"); Text(text ?? "~") }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .task(id: "\(provider.quota.raw.text) \(provider.baseURL) \(provider.apiKey)") {
                    let key = "\(provider.id) \(provider.quota.raw.text) \(provider.apiKey)"
                    if let (date, value) = Self.known[key], date.timeIntervalSinceNow > -120 { text = value; return }
                    do {
                        let value = try await Client(provider, transport: engine.transport).balance() ?? "~"
                        Self.known[key] = (.now, value)
                        text = value
                    } catch { if !Task.isCancelled { text = "Error: \(error.localizedDescription)" } }
                }
        }
    }
}
