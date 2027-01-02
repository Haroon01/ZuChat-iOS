import SwiftUI
import ZuChatCore

/// What can be chosen beside the models, such as the one that is used elsewhere
struct ModelChoice: Identifiable {
    let title: String
    let isSelected: Bool
    let select: () -> Void
    var id: String { title }
}

/// The sheet with the models. A row shows only what is compared, its name and price; everything else is under the chosen one.
struct ModelPicker: View {
    @Environment(\.closePanel) private var close
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    /// The one in use, also when a choice stands for it
    let selected: ID?
    /// Without one the sheet has no strength to set
    let thinking: Binding<ReasoningLevel>?
    var choices: [ModelChoice] = []
    let onSelect: (Model) -> Void
    @State private var query = ""
    /// The company that is open. Until another one is tapped, that of the model in use.
    @State private var company: String?
    @State private var showsFavourites = false
    @State private var showsAll = false
    /// Of the height under the title bar, without the lowest quarter of the sheet, which stays for the models
    @State private var room = 0.0
    @State private var problem: String?

    var body: some View {
        // Compared by OpenRouter's id, as models saved by older versions have ids of their own
        let model = engine.model(selected), chosen = choices.contains(where: \.isSelected) ? nil : model
        Group {
            if engine.models.isEmpty { missing } else if !query.isBlank { results(chosen) } else if showsFavourites { favouriteList(chosen) } else { browser(model, chosen) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scrollDismissesKeyboard(.immediately)
        // What is below goes on under it
        .safeAreaBar(edge: .top) { bar }
        .autocorrectionDisabled()
        .presentationBackground(theme.page)
        .task {
            if engine.models.isEmpty { await load() }
            if let chosen = engine.model(selected) { engine.uptime.appeared(chosen) }
        }
        .task { await app.credit.update() }
    }

    // MARK: The top, which stays

    private var bar: some View {
        VStack(spacing: 14) {
            HStack {
                round("Close", "xmark", close)
                Spacer(minLength: 8)
                VStack(spacing: 0) {
                    Text("Select Model").font(.headline).accessibilityAddTraits(.isHeader)
                    // Without an answer there is nothing to say; the page of OpenRouter tells why
                    if let text = app.credit.text { Text("\(text) left").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Balance \(text)") }
                }
                .multilineTextAlignment(.center)
                Spacer(minLength: 8)
                round("Favourites", showsFavourites ? "star.fill" : "star", isOn: showsFavourites) {
                    query = ""
                    showsFavourites.toggle()
                }
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search", text: $query)
                if !query.isEmpty { Button("Clear", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(theme.card, in: .capsule)
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 6)
    }

    private func round(_ title: String, _ symbol: String, isOn: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isOn ? .yellow : .primary)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
                .touchGlass(in: .circle)
        }
        .buttonStyle(Bare())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Companies

    private func browser(_ model: Model?, _ chosen: Model?) -> some View {
        let companies = engine.models.companies, own = model.flatMap { engine.models.folder(of: $0) }
        let folder = companies.first { $0.id == company } ?? own ?? companies.first
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if engine.settings.apiKey.isBlank {
                    Button {
                        close()
                        app.path.append(.openRouter)
                    } label: { RowLabel("Add a Key", "ZuChat needs a key of OpenRouter before you can chat", symbol: "key").padding(.horizontal, 16).padding(.vertical, 10).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .background(theme.card, in: .rect(cornerRadius: ModelSheet.corner))
                }
                ForEach(choices) { choice($0, model) }
                CompaniesCard(companies: companies, chosen: folder?.id, room: room - 8, isOpen: $showsAll) { company = $0 }
                if let folder { models(folder.name, folder.items, chosen, name: \.short).id(folder.id) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .filmed("sheet")
        // The keyboard takes from one what it adds to the other
        .onGeometryChange(for: Double.self) { view in
            let below = view.size.height + view.safeAreaInsets.bottom
            return (below - (below + view.safeAreaInsets.top) / 4).rounded()
        } action: { room = $0 }
    }

    private func choice(_ choice: ModelChoice, _ model: Model?) -> some View {
        VStack(spacing: 0) {
            Button { withAnimation(.snappy) { choice.select() } } label: {
                HStack(spacing: 10) {
                    Text(choice.title).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    ModelTick(isShown: choice.isSelected)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
            // The model it stands for thinks as it is told here
            if choice.isSelected, let thinking, model?.can(.reasoning) == true {
                ModelLine()
                StrengthRow(level: thinking)
            }
        }
        .background(theme.card, in: .rect(cornerRadius: ModelSheet.corner))
    }

    // MARK: Lists

    private func results(_ chosen: Model?) -> some View {
        let items = engine.models.matching(query)
        return ScrollView {
            models(items.isEmpty ? "No results" : "Results", items, chosen, name: \.full, showsIcon: true)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
        }
    }

    private func models(_ title: String, _ items: [ModelFolder.Item], _ chosen: Model?, name: KeyPath<ModelFolder.Item, String>, showsIcon: Bool = false) -> some View {
        let starred = Set(favourites.map(\.slug)), first = items.first?.id
        return VStack(alignment: .leading, spacing: 7) {
            heading(title)
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    if item.id != first { ModelLine() }
                    row(item, item[keyPath: name], chosen, starred, showsIcon: showsIcon).background(item.model.slug == chosen?.slug ? ModelSheet.chosen : .clear)
                }
            }
            .background(theme.card)
            .clipShape(.rect(cornerRadius: ModelSheet.corner))
        }
    }

    /// A list of iOS, for the order that is changed with a finger
    private func favouriteList(_ chosen: Model?) -> some View {
        let favourites = favourites, starred = Set(favourites.map(\.slug))
        return List {
            Section {
                ForEach(favourites) { model in
                    let item = engine.models.item(model)
                    row(item, item.full, chosen, starred, showsIcon: true)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(theme.card.overlay(model.slug == chosen?.slug ? ModelSheet.chosen : .clear))
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 16 }
                        .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
                }
                .onMove { from, to in
                    var ids = favourites.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    engine.settings.favourites = ids + engine.settings.favourites.filter { !ids.contains($0) }
                }
            } header: {
                heading("Favourites").textCase(nil).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 7, trailing: 0))
            } footer: { if favourites.isEmpty { Text("The star under the model in use adds it here.") } }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .contentMargins(.top, 8, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 52)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(Color.secondary).padding(.leading, 16).accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: ModelFolder.Item, _ name: String, _ chosen: Model?, _ starred: Set<String>, showsIcon: Bool) -> some View {
        let slug = item.model.slug, isFavourite = starred.contains(slug)
        return ModelRow(model: item.model, name: name, showsIcon: showsIcon, isChosen: slug == chosen?.slug, isFavourite: isFavourite, thinking: thinking) {
            // It stays open, for what can be set under the model
            withAnimation(.snappy) { onSelect(item.model) }
            company = engine.models.folder(of: item.model)?.id
        } onStar: {
            // Worked out first, as the settings cannot be read while they change
            let same = Set(engine.settings.favourites.filter { engine.model($0)?.slug == slug })
            withAnimation { if isFavourite { engine.settings.favourites.removeAll { same.contains($0) } } else { engine.settings.favourites.append(item.model.id) } }
        }
    }

    /// Only those that can be chosen. The others stay in the settings, in case OpenRouter brings them back.
    private var favourites: [Model] { engine.settings.favourites.compactMap(engine.model).filter { !$0.isGone } }

    // MARK: The first time

    /// Before the list was loaded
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
}

enum ModelSheet {
    static let corner = 26.0
    /// Over the card, behind the model in use
    static let chosen = Color.primary.opacity(0.04)
}

extension View {
    /// For the tests: writes down how the scroll view moves, when they ask for it
    @ViewBuilder func filmed(_ name: String) -> some View {
        #if DEBUG
        if CommandLine.arguments.contains("--many-models") {
            onScrollGeometryChange(for: Double.self) { $0.contentOffset.y } action: { _, new in Demo.step("\(name) \(new.rounded())", in: "logos.txt") }
        } else { self }
        #else
        self
        #endif
    }
}
