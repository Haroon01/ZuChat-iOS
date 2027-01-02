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
    /// The groups of that company that are open
    @State private var opened: Set<ModelFolder.Group.Kind> = []
    /// The model in use was chosen in an open group. It shows everything there, and nothing comes in above it and moves it away from the finger.
    @State private var isChosenInGroup = false
    @State private var showsFavourites = false
    @State private var showsAll = false
    /// Of the height under the title bar, without the lowest quarter of the sheet, which stays for the models
    @State private var room = 0.0
    @State private var rest = SheetRest()
    /// Above the models, so that the sheet opens with a part of a row at its bottom edge, which says that there is more
    @State private var nudge = 0.0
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
        let companies = engine.models.companies, folder = shownFolder(model)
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
                CompaniesCard(companies: companies, chosen: folder?.id, room: room - 8, isOpen: $showsAll) { show($0, from: folder) }
                if let folder {
                    VStack(alignment: .leading, spacing: 14) {
                        // It must not take a search to see what is in use
                        if let chosen, !isChosenInGroup, folder.isFolded(chosen), let item = folder.items.first(where: { $0.model.slug == chosen.slug }) { models("In Use", [item], chosen, name: \.name) }
                        models(folder.name, folder.main, chosen, name: \.name)
                        if !folder.groups.isEmpty { groups(folder, chosen) }
                    }
                    .padding(.top, nudge)
                    .id(folder.id)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .coordinateSpace(.named(SheetRest.space))
            .onGeometryChange(for: Double.self) { $0.size.height } action: { rest.end = $0 }
        }
        .filmed("sheet")
        .onGeometryChange(for: Double.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { rest.edge = $0 }
        .task {
            // Once, when the sheet has its size. Later a shift would only be in the way.
            guard !rest.isDone else { return }
            try? await Task.sleep(for: .milliseconds(50))
            rest.isDone = true
            nudge = rest.nudge
        }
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

    /// The one whose models are shown
    private func shownFolder(_ model: Model?) -> ModelFolder? {
        let companies = engine.models.companies
        return companies.first { $0.id == company } ?? model.flatMap { engine.models.folder(of: $0) } ?? companies.first
    }

    private func show(_ id: String?, from folder: ModelFolder?) {
        if id != folder?.id { (opened, isChosenInGroup) = ([], false) }
        company = id
    }

    // MARK: Groups

    /// What is not among the main models, folded up
    private func groups(_ folder: ModelFolder, _ chosen: Model?) -> some View {
        let starred = Set(favourites.map(\.slug)), first = folder.groups.first?.kind
        // Not a lazy one: inside another stack it changes the place of the sheet when it grows
        return VStack(spacing: 0) {
            ForEach(folder.groups) { group in
                let isOpen = opened.contains(group.kind)
                if group.kind != first { ModelLine() }
                GroupRow(title: group.kind.rawValue, count: group.items.count, isOpen: isOpen) {
                    withAnimation(.snappy) {
                        if isOpen { opened.remove(group.kind) } else { opened.insert(group.kind) }
                        if isOpen, let chosen, group.items.contains(where: { $0.model.slug == chosen.slug }) { isChosenInGroup = false }
                    }
                }
                .modifier(Placed(rest: rest, name: group.kind.rawValue))
                if isOpen {
                    ForEach(group.items) { item in
                        ModelLine()
                        row(item, item.name, chosen, starred, showsIcon: false, isInGroup: true).background(item.model.slug == chosen?.slug ? ModelSheet.chosen : .clear)
                    }
                }
            }
        }
        .background(theme.card)
        .clipShape(.rect(cornerRadius: ModelSheet.corner))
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
        let rows = ForEach(items) { item in
            if item.id != first { ModelLine() }
            row(item, item[keyPath: name], chosen, starred, showsIcon: showsIcon).background(item.model.slug == chosen?.slug ? ModelSheet.chosen : .clear).modifier(Placed(rest: rest, name: title + item.id))
        }
        return VStack(alignment: .leading, spacing: 7) {
            heading(title)
            // Results can be very many
            Group { if showsIcon { LazyVStack(spacing: 0) { rows } } else { VStack(spacing: 0) { rows } } }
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

    private func row(_ item: ModelFolder.Item, _ name: String, _ chosen: Model?, _ starred: Set<String>, showsIcon: Bool, isInGroup: Bool = false) -> some View {
        let slug = item.model.slug, isFavourite = starred.contains(slug)
        return ModelRow(model: item.model, name: name, showsIcon: showsIcon, isChosen: slug == chosen?.slug, isFavourite: isFavourite, thinking: thinking) {
            // It stays open, for what can be set under the model
            let new = engine.models.folder(of: item.model), wasOnTop = !isChosenInGroup && chosen.map { new?.isFolded($0) == true } == true
            show(new?.id, from: shownFolder(engine.model(selected)))
            withAnimation(.snappy) {
                // What is on top already only changes its model
                isChosenInGroup = isInGroup && !wasOnTop
                onSelect(item.model)
            }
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

/// How the sheet lies when it opens, measured once
@MainActor final class SheetRest {
    nonisolated static let space = "models"
    /// From the top of what scrolls: each row, the end, and where the screen ends
    var rows: [String: ClosedRange<Double>] = [:], end = 0.0, edge = 0.0
    var isDone = false

    /// The smallest shift that leaves a part of a row at the edge, large enough to see its name and small enough to see that it is cut off.
    /// None when nothing is beyond the edge.
    var nudge: Double {
        guard end - 24 > edge else { return 0 }
        // Up is allowed for a few points only, as the gap there has no more
        let shifts: [Double] = (0...36).map(Double.init).flatMap { $0 <= 6 ? [-$0, $0] : [$0] }
        for shift in shifts {
            for row in rows.values {
                let seen: Double = edge - row.lowerBound - shift, hidden: Double = row.upperBound + shift - edge
                if seen >= 20, hidden >= 8 { return shift }
            }
        }
        return 0
    }
}

/// Tells where a row lies when the sheet opens
private struct Placed: ViewModifier {
    let rest: SheetRest
    let name: String

    func body(content: Content) -> some View {
        content.onGeometryChange(for: ClosedRange<Double>.self) { view in
            let frame = view.frame(in: .named(SheetRest.space))
            return frame.minY...frame.maxY
        } action: { if !rest.isDone { rest.rows[name] = $0 } }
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
