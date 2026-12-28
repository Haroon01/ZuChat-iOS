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

    var body: some View {
        let providers = engine.settings.providers.filter { $0.enabled && $0.models.contains { $0.type == .chat } }
        ScrollViewReader { reader in
            VStack(spacing: 0) {
                PanelTitle("Select Model")
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Enter model name to search", text: $query)
                    if !query.isEmpty { Button("Clear", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
                .background(.quaternary, in: .capsule)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                List {
                    if providers.isEmpty { Text("No available AI providers, please add in settings").foregroundStyle(.secondary) }
                    let favourites = engine.settings.favourites.compactMap(engine.settings.model)
                    if !favourites.isEmpty, query.isBlank {
                        Section("Favorites") {
                            ForEach(favourites) { model in
                                // Its own id, as the model is also listed under its provider
                                row(model).id("favourite \(model.id)")
                            }
                            .onMove { engine.settings.favourites.move(fromOffsets: $0, toOffset: $1) }
                        }
                    }
                    ForEach(providers) { provider in
                        let models = provider.models.filter { $0.type == .chat }.matching(query)
                        if !models.isEmpty {
                            Section {
                                if !isCollapsed(provider) { ForEach(models) { row($0) } }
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
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 9)
                                            .glassEffect(theme.glass.interactive(), in: .capsule)
                                    }
                                    .buttonStyle(.plain)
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

    private func row(_ model: Model) -> some View {
        let isFavourite = engine.settings.favourites.contains(model.id)
        return HStack(spacing: 12) {
            Button {
                onSelect(model)
                close()
            } label: { ModelLabel(model: model).contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.id == selected ? .isSelected : [])
            Button("Favorites", systemImage: isFavourite ? "heart.fill" : "heart") {
                withAnimation { if isFavourite { engine.settings.favourites.removeAll { $0 == model.id } } else { engine.settings.favourites.append(model.id) } }
            }
            .labelStyle(.iconOnly)
            // Hundreds of pieces of glass would slow the list down
            .buttonStyle(.borderless)
            .foregroundStyle(isFavourite ? .red : .secondary)
        }
        .listRowBackground(model.id == selected ? AnyView(RoundedRectangle(cornerRadius: Corner.block).fill(theme.bubble.opacity(0.7)).padding(.horizontal, 8)) : AnyView(Color.clear))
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

    var body: some View {
        HStack(spacing: 12) {
            ModelIcon(name: model.slug, size: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(model.title).font(.body.weight(.medium)).lineLimit(2)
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
                    if model.can(.reasoning) { Badge(text: "", symbol: "lightbulb", color: .blue).accessibilityLabel("Reasoning") }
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
