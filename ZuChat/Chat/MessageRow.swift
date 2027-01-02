import SwiftUI
import ZuChatCore

struct MessageRow: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let node: Node
    let session: Session
    let assistant: Assistant
    let isWriting: Bool
    let isLast: Bool
    /// The text of the bubble can be selected
    @State private var isSelecting = false
    @Environment(\.chatScroll) private var scroll
    /// Was drawn once, with the dots: a reply that begins with its text grows out of them too
    @State private var hasBegun = false

    var body: some View {
        let message = node.message
        let display = engine.settings.display
        if message.isCheckpoint {
            CheckpointRow(message: message, onEdit: edit, onDelete: delete)
        } else {
            let isUser = message.role == .user
            let groups = shownGroups(message.parts)
            let waits = isWriting && (Self.waits(message, display) || !hasBegun && Self.canWait(message, display) && message.text.count < 80)
            VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                    // A reply is one bubble with its thinking, unless each paragraph gets its own
                    if isUser || !display.replyBubble || display.splitsBubbles {
                        ForEach(groups) { group in
                            content(group, message, isUser, display, isLast: group.id == groups.last?.id).transition(.opacity)
                        }
                    } else if waits || !groups.isEmpty {
                        // The bubble of the dots becomes that of the text: it stays the same one and only grows
                        HStack(spacing: 10) {
                            bubble(isUser: false, isWide: Self.isWide(groups), isTyping: waits) {
                                ZStack(alignment: .topLeading) {
                                    if waits { TypingDots().transition(.opacity) } else {
                                        VStack(alignment: .leading, spacing: 10) {
                                            ForEach(groups) { group in content(group, message, false, display, isInside: true).transition(.opacity) }
                                        }
                                        .transition(.opacity)
                                    }
                                }
                            }
                            if waits, let status = session.status { Text(status).font(.footnote).foregroundStyle(.secondary).transition(.opacity) }
                        }
                        .animation(.spring(duration: 0.45, bounce: 0.24), value: waits)
                    }
                }
                // A reply that is still growing would move under its own menu
                .modifier(Lifted(id: node.id, isWriting: isWriting, color: isUser ? theme.bubble : display.replyBubble ? theme.reply : theme.background,
                                 height: (node.messages.count > 1 ? 530 : 400) + (isUser ? 0 : 44), long: { longMenu(message) }) { if hasMenu { menu(message) } })
                .padding(isUser ? .leading : .trailing, isUser ? 56 : display.replyBubble ? 24 : 0)
                if !message.citations.isEmpty { Citations(citations: message.citations) }
                if !session.isRunning, let failure = engine.failedReply(in: session.id), failure.nodeID == node.id {
                    FailedReply(failure: failure, session: session).transition(.opacity)
                } else if message.isCutOff, !isWriting { CutOff(session: session, canGoOn: isLast && !session.isRunning).transition(.opacity) }
                if display.showsTokens, !isWriting, let usage = message.usage, !isUser {
                    UsageLine(message: message, usage: usage, cost: engine.cost(of: message), session: session).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
            .task {
                try? await Task.sleep(for: .milliseconds(40))
                hasBegun = true
            }
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == "zuchat-citation" { return openCitation(String(url.absoluteString.dropFirst(16)), message) }
                return WebSheet.answer(url)
            })
        }
    }

    // MARK: Parts

    private enum Kind { case steps([Part]), chart(ChartData), part(Part) }
    private struct Group: Identifiable { let id: Int; let kind: Kind }

    /// Thinking and tool calls that follow each other form one block
    private func groups(_ parts: [Part]) -> [Group] {
        var result: [Group] = [], steps: [Part] = [], start = 0
        func flush() {
            if !steps.isEmpty { result.append(Group(id: start, kind: .steps(steps))) }
            steps = []
        }
        for (index, part) in parts.enumerated() {
            switch part.kind {
            case .tool(let tool):
                if tool.name == LocalTools.chart, tool.isExecuted, let data = try? ChartData(tool.arguments) {
                    flush()
                    result.append(Group(id: index, kind: .chart(data)))
                    continue
                }
                fallthrough
            case .reasoning, .serverTool, .notice:
                if case .reasoning(let reasoning) = part.kind, reasoning.text.isBlank, reasoning.finishedAt != nil { continue }
                if steps.isEmpty { start = index }
                steps.append(part)
            default:
                guard part.isUserContent || part.imageURL != nil else { continue }
                flush()
                result.append(Group(id: index, kind: .part(part)))
            }
        }
        flush()
        return result
    }

    /// Long text and charts fill the width anyway, which saves measuring them
    private static func isWide(_ groups: [Group]) -> Bool {
        var length = 0
        for group in groups {
            switch group.kind {
            case .chart: return true
            case .steps: break
            case .part(let part): if case .text(let text) = part.kind { length += text.count }
            }
        }
        return length > 400
    }

    private static func canWait(_ message: Message, _ display: Display) -> Bool { message.role == .assistant && display.replyBubble && !display.splitsBubbles }

    /// The reply has its bubble already, but nothing to read in it yet
    static func waits(_ message: Message, _ display: Display) -> Bool {
        guard canWait(message, display) else { return false }
        return !message.parts.contains { part in
            if let tool = part.tool { return tool.isPending || tool.name == LocalTools.chart && tool.isExecuted }
            return part.reasoning == nil && part.serverTool == nil && part.isUserContent
        }
    }

    /// Thinking stays hidden behind the three dots until there is something to read below it, or something to decide
    private func shownGroups(_ parts: [Part]) -> [Group] {
        var shown = groups(parts)
        while isWriting, case .steps(let steps)? = shown.last?.kind, !steps.contains(where: { $0.tool?.isPending == true }) { shown.removeLast() }
        return shown
    }

    @ViewBuilder private func content(_ group: Group, _ message: Message, _ isUser: Bool, _ display: Display, isInside: Bool = false, isLast: Bool = true) -> some View {
        switch group.kind {
        case .steps(let steps):
            let view = StepsView(steps: steps, session: session, assistant: assistant, isWriting: isWriting, isInside: display.replyBubble)
            if isInside || !display.replyBubble { view } else { bubble(isUser: false, hasTail: isLast) { view } }
        case .chart(let data): ChartCard(data: data)
        case .part(let part):
            switch part.kind {
            case .text(let text):
                let shown = text.applying(assistant.regexes, to: isUser ? .user : .assistant, visual: true)
                let isGrowing = isWriting && group.id == message.parts.count - 1
                if isUser {
                    bubble(isUser: true, isWide: shown.count > 400, hasTail: isLast) { MarkdownView(text: shown).environment(\.selectsText, isSelecting) }
                        .modifier(Landing(id: node.id))
                        .gesture(TapGesture().onEnded { edit() }, isEnabled: !isSelecting)
                } else {
                    // The one of SwiftUI, as there is another in here
                    SwiftUI.Group {
                        if display.replyBubble, !isInside {
                            let texts = Markdown.paragraphs(shown)
                            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                                bubble(isUser: false, isWide: text.count > 400, hasTail: isLast && index == texts.count - 1) { MarkdownView(text: text, isWriting: isGrowing).environment(\.selectsText, isSelecting) }
                            }
                        } else {
                            MarkdownView(text: shown, isWriting: isGrowing).environment(\.selectsText, isSelecting)
                        }
                    }
                    // Past the menu, straight to the paragraph
                    .simultaneousGesture(TapGesture(count: 2).onEnded { select(afterMenu: false) }, isEnabled: hasMenu)
                }
            case .image(let url): PictureTile(url: url).frame(maxWidth: 300, alignment: isUser ? .trailing : .leading)
            case .video, .audio, .document: FileChip(part: part)
            default: EmptyView()
            }
        }
    }

    private func bubble(isUser: Bool, isWide: Bool = false, hasTail: Bool = true, isTyping: Bool = false, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .modifier(HugsText(isWide: isWide))
            .environment(\.theme, theme.on(sent: isUser))
            .foregroundStyle(isUser ? theme.bubbleText : .primary)
            // Code and tables on the blue look as in the dark
            .modifier(Darkens(isActive: isUser && theme.bubbleText == .white))
            .padding(.horizontal, isTyping ? Bubble.typingSide : Bubble.side)
            .padding(.vertical, isTyping ? Bubble.typingTop : Bubble.top)
            .background {
                ZStack(alignment: .bottomLeading) {
                    BubbleShape(isSent: isUser, hasTail: hasTail && !isTyping)
                    if isTyping { TypingTail().transition(.scale(scale: 0.2, anchor: .topTrailing)) }
                }
                .foregroundStyle(isUser ? theme.bubble : theme.reply)
            }
            .contentShape(.rect)
    }

    // MARK: Its menu

    private struct Entry: Identifiable {
        let title: String, symbol: String
        var isOff = false, isDestructive = false
        let action: () -> Void
        var id: String { title }
    }

    private struct Entries: Identifiable {
        let title: String
        let items: [Entry]
        var id: String { title }
    }

    private func entries(_ message: Message) -> [Entries] {
        let model = engine.model(message.modelID)?.title ?? ModelName.title(slug: message.modelSlug, name: message.modelName)
        var result = [Entries(title: [message.createdAt.formatted(date: .abbreviated, time: .shortened), message.role == .assistant ? model : nil].compactMap { $0 }.joined(separator: " · "), items: [
            Entry(title: "Copy", symbol: "doc.on.doc") { copy(message) },
            Entry(title: "Select and Copy", symbol: "character.cursor.ibeam", isOff: message.text.isBlank) { select() },
        ] + (message.role == .assistant ? [
            Entry(title: "Quote", symbol: "text.quote", isOff: message.text.isBlank || app.editing != nil) {
                isSelecting = true
                scroll?.reads {
                    isSelecting = false
                    if let text = $0 { quote(text) }
                }
            },
        ] : []) + [
            Entry(title: "Edit", symbol: "pencil", action: edit),
            Entry(title: "Regenerate", symbol: "arrow.clockwise", isOff: session.isRunning) { engine.regenerate(message.id, in: session) },
        ] + (session.isTemporary ? [] : [
            Entry(title: "Create a fork", symbol: "arrow.triangle.branch") { if let fork = engine.fork(message.id, in: session) { app.show(fork) } },
        ]))]
        if node.messages.count > 1 {
            result.append(Entries(title: "Version \(node.selected + 1) of \(node.messages.count)", items: [
                Entry(title: "Previous version", symbol: "chevron.left", isOff: node.selected == 0) { withAnimation { engine.select(node.selected - 1, of: node.id, in: session) } },
                Entry(title: "Next version", symbol: "chevron.right", isOff: node.selected == node.messages.count - 1) { withAnimation { engine.select(node.selected + 1, of: node.id, in: session) } },
            ]))
        }
        result.append(Entries(title: "", items: [Entry(title: "Delete", symbol: "trash", isOff: session.isRunning, isDestructive: true, action: delete)]))
        return result
    }

    private var hasMenu: Bool { !(isLast && session.isRunning) && !isSelecting }

    @ViewBuilder private func menu(_ message: Message) -> some View {
        ForEach(entries(message)) { group in
            Section(group.title) {
                ForEach(group.items) { item in Button(item.title, systemImage: item.symbol, role: item.isDestructive ? .destructive : nil, action: item.action).disabled(item.isOff) }
            }
        }
    }

    /// The same for a message that is too long to be lifted by SwiftUI
    private func longMenu(_ message: Message) -> UIMenu? {
        guard hasMenu else { return nil }
        return UIMenu(children: entries(message).map { group in
            UIMenu(title: group.title, options: .displayInline, children: group.items.map { item in
                var looks: UIMenuElement.Attributes = []
                if item.isOff { looks.insert(.disabled) }
                if item.isDestructive { looks.insert(.destructive) }
                return UIAction(title: item.title, image: UIImage(systemName: item.symbol), attributes: looks) { _ in item.action() }
            })
        })
    }

    // MARK: Doing

    private func copy(_ message: Message) {
        Clipboard.copy(message.text)
        app.confirm()
    }

    /// Afterwards for a paragraph that was held, and at once for one that was tapped twice
    private func select(afterMenu: Bool = true) {
        guard let scroll else { return }
        isSelecting = true
        var onQuote: ((String) -> Void)?
        if node.message.role == .assistant, app.editing == nil { onQuote = { quote($0) } }
        scroll.selects(in: node.id, afterMenu: afterMenu, onQuote: onQuote) { isSelecting = false }
    }

    private func quote(_ text: String) { withAnimation(.snappy) { session.quote = text } }

    private func edit() {
        guard !session.isRunning else { return }
        app.edit(node.message)
    }

    private func delete() {
        guard !session.isRunning else { return }
        withAnimation { engine.delete(node.message.id, in: session) }
    }

    private func openCitation(_ id: String, _ message: Message) -> OpenURLAction.Result {
        for tool in message.tools where tool.name == "search_web" {
            let items = (try? JSON(parsing: tool.outputText))?["items"].array ?? []
            if let url = items.first(where: { $0["id"].content == id })?["url"].string.flatMap(URL.init) { return WebSheet.answer(url) }
        }
        return .discarded
    }
}

/// What iOS lifts out of the chat for the menu of a message: its bubble, or a part of one that is longer than that
private struct Lifted<Items: View>: ViewModifier {
    @Environment(\.chatScroll) private var scroll
    let id: ID
    let isWriting: Bool
    let color: Color
    /// How tall the menu is, about
    let height: Double
    let long: () -> UIMenu?
    @ViewBuilder let items: () -> Items
    /// Only of a long message
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
        let isWriting = isWriting, isLong = frame != nil
        content
            .contentShape(.contextMenuPreview, .rect(cornerRadius: Bubble.corner))
            .contextMenu { if !isLong { items() } }
            .onGeometryChange(for: CGRect?.self) { space in
                isWriting || space.size.height <= Bubble.longest ? nil : space.frame(in: .named(RowStack.space))
            } action: { frame = $0 }
            // What the menu needs is asked for as it opens, so it is kept up to date here with every change of the row
            .background { if let frame { Teller(id: id, message: .init(frame: frame, color: UIColor(color), height: height, menu: long), scroll: scroll) } }
    }

    private struct Teller: UIViewRepresentable {
        let id: ID
        let message: ChatScroll.LongMessage
        let scroll: ChatScroll?

        final class Holder {
            var id: ID?
            weak var scroll: ChatScroll?
        }

        func makeCoordinator() -> Holder { Holder() }
        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.isUserInteractionEnabled = false
            return view
        }
        func updateUIView(_ view: UIView, context: Context) {
            (context.coordinator.id, context.coordinator.scroll) = (id, scroll)
            scroll?.long[id] = message
        }
        static func dismantleUIView(_ view: UIView, coordinator: Holder) { if let id = coordinator.id { coordinator.scroll?.long[id] = nil } }
    }
}

private struct Darkens: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let isActive: Bool
    func body(content: Content) -> some View { content.environment(\.colorScheme, isActive ? .dark : scheme) }
}

/// The outline of a bubble in Messages. The tail lies outside of the frame.
nonisolated struct BubbleShape: Shape {
    let isSent: Bool
    var hasTail = true

    func path(in rect: CGRect) -> Path {
        let r = min(Bubble.corner, rect.height / 2)
        guard hasTail, rect.height >= 30 else { return Path(roundedRect: rect, cornerRadius: r, style: .continuous) }
        // Drawn with the tail on the left, which is a received message; a sent one is its mirror image
        let w = rect.width, h = rect.height, k = r * 0.4477
        var path = Path()
        path.move(to: CGPoint(x: 18, y: h))
        path.addLine(to: CGPoint(x: w - r, y: h))
        path.addCurve(to: CGPoint(x: w, y: h - r), control1: CGPoint(x: w - k, y: h), control2: CGPoint(x: w, y: h - k))
        path.addLine(to: CGPoint(x: w, y: r))
        path.addCurve(to: CGPoint(x: w - r, y: 0), control1: CGPoint(x: w, y: k), control2: CGPoint(x: w - k, y: 0))
        path.addLine(to: CGPoint(x: r, y: 0))
        path.addCurve(to: CGPoint(x: 0, y: r), control1: CGPoint(x: k, y: 0), control2: CGPoint(x: 0, y: k))
        path.addLine(to: CGPoint(x: 0, y: h - 11))
        path.addCurve(to: CGPoint(x: -4.5, y: h), control1: CGPoint(x: 0, y: h - 2), control2: CGPoint(x: -4.5, y: h))
        path.addCurve(to: CGPoint(x: 7, y: h - 4), control1: CGPoint(x: -0.5, y: h + 0.5), control2: CGPoint(x: 4, y: h - 1))
        path.addCurve(to: CGPoint(x: 18, y: h), control1: CGPoint(x: 11, y: h - 0.5), control2: CGPoint(x: 15, y: h))
        path.closeSubpath()
        return path.applying(isSent ? CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.maxX, ty: rect.minY) : CGAffineTransform(translationX: rect.minX, y: rect.minY))
    }
}

/// The bubble in which someone is typing in Messages
struct TypingBubble: View {
    @Environment(\.theme) private var theme

    var body: some View {
        TypingDots()
            .padding(.horizontal, Bubble.typingSide)
            .padding(.vertical, Bubble.typingTop)
            .background {
                ZStack(alignment: .bottomLeading) {
                    Capsule()
                    TypingTail()
                }
                .foregroundStyle(theme.reply)
            }
            .padding(.bottom, 6)
    }
}

/// Two drops that lead away from the bubble
private struct TypingTail: View {
    var body: some View {
        ZStack {
            Circle().frame(width: 11.5, height: 11.5).offset(x: 0, y: 1)
            Circle().frame(width: 5.5, height: 5.5).offset(x: -8, y: 9)
        }
        .frame(width: 12, height: 12)
    }
}

/// The three dots, with a wave that runs through them from left to right
struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        // They only fade slowly
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill)) { time in
            let t = time.date.timeIntervalSinceReferenceDate
            HStack(spacing: Bubble.dotGap) {
                ForEach(0..<3) { index in
                    let phase: Double = t / 1.2 - Double(index) * 0.2
                    let wave: Double = isStill ? 0.5 : (1 + sin(phase * 2 * Double.pi)) / 2
                    Circle().fill(Color(uiColor: .systemGray)).opacity(0.35 + wave * 0.65).frame(width: Bubble.dot, height: Bubble.dot)
                }
            }
        }
        .frame(height: 20)
        .accessibilityLabel("Generating")
    }
}

/// The sizes that Messages itself uses on iOS 27, for text of the usual size
nonisolated enum Bubble {
    /// The room around the text, which makes a bubble with one line 40.3 points high
    static let side = 14.0
    static let top = 10.0
    static let corner = 20.0
    /// A taller one is not lifted as a whole for its menu
    static let longest = 330.0
    /// Between two bubbles
    static let gap = 10.0
    /// The bubble with the dots is 57.5 by 35
    static let typingSide = 12.0
    static let typingTop = 7.5
    static let dot = 8.5
    static let dotGap = 4.0
}

/// Text blocks fill the width they get; in a bubble they should be as wide as their text
private struct HugsText: ViewModifier {
    let isWide: Bool
    func body(content: Content) -> some View { Hugging(isWide: isWide) { content } }

    private struct Hugging: Layout {
        let isWide: Bool

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let view = subviews.first else { return .zero }
            if isWide, let width = proposal.width, width.isFinite { return CGSize(width: width, height: view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height) }
            let ideal = view.sizeThatFits(.unspecified)
            let width = min(proposal.width ?? .infinity, ideal.width.rounded(.up))
            return view.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}

struct FileChip: View {
    @Environment(\.theme) private var theme
    @Environment(Engine.self) private var engine
    let part: Part
    @State private var file: OpenFile?

    private struct OpenFile: Identifiable { let id = UUID(); let url: URL }

    var body: some View {
        Button {
            if let url = part.url.flatMap(engine.store.files.locate) { file = OpenFile(url: url) }
        } label: {
            Label(Self.name(part), systemImage: Self.symbol(part))
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.onGlass, in: .capsule)
        }
        .buttonStyle(.plain)
        .sheet(item: $file) { QuickLook(url: $0.url, name: Self.name(part)).ignoresSafeArea() }
    }

    static func name(_ part: Part) -> String {
        switch part.kind {
        case .document(_, let name, _): name
        case .video: "Video"
        case .audio: "Audio"
        default: "Picture"
        }
    }

    static func symbol(_ part: Part) -> String {
        switch part.kind {
        case .video: "film"
        case .audio: "waveform"
        case .image: "photo"
        case .document(_, _, let mime):
            mime == "application/pdf" ? "doc.richtext" : mime.contains("presentation") ? "rectangle.on.rectangle" : mime.contains("epub") ? "book" : "doc.text"
        default: "doc"
        }
    }
}

private struct Citations: View {
    @Environment(\.theme) private var theme
    let citations: [Citation]
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                Label("\(citations.count) Citations", systemImage: "globe").font(.footnote.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 7)
                    .background(theme.onGlass, in: .capsule)
            }
            .buttonStyle(.plain)
            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(citations.enumerated()), id: \.offset) { index, citation in
                        if let url = URL(string: citation.url) {
                            Link("\(index + 1). \(citation.title.nonBlank ?? citation.url)", destination: url).font(.footnote).lineLimit(2).multilineTextAlignment(.leading)
                        }
                    }
                }
                .padding(.leading, 8)
            }
        }
    }
}

/// The summary that replaces everything above it
private struct CheckpointRow: View {
    @Environment(\.theme) private var theme
    let message: Message
    let onEdit: () -> Void
    let onDelete: () -> Void
    @State private var isOpen = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                VStack { Divider() }
                Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                    Label("Context compressed", systemImage: "arrow.down.right.and.arrow.up.left").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Edit", systemImage: "pencil", action: onEdit)
                    Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                }
                VStack { Divider() }
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    MarkdownView(text: message.text, scale: 0.88)
                    HStack {
                        Button("Edit", systemImage: "pencil", action: onEdit)
                        Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                    }
                    .font(.footnote)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                }
                .padding(14)
                .background(theme.code, in: .rect(cornerRadius: Corner.block))
            }
        }
    }
}
