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
    @State private var showsText = false
    @State private var asksRegenerate = false
    @State private var asksDelete = false

    var body: some View {
        let message = node.message
        let display = engine.settings.display
        if message.isCheckpoint {
            CheckpointRow(message: message, onEdit: edit, onDelete: delete)
        } else {
            let isUser = message.role == .user
            VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                if !message.isEmpty { header(message, isUser, display) }
                VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                    ForEach(groups(message.parts)) { group in
                        content(group, message, isUser, display).transition(.opacity)
                    }
                }
                .contentShape(.contextMenuPreview, .rect(cornerRadius: Corner.block))
                // A reply that is still growing would move under its own menu
                .contextMenu { if !(isLast && session.isRunning) { menu(message) } }
                .padding(.leading, isUser ? 40 : 0)
                if !message.citations.isEmpty { Citations(citations: message.citations) }
                if display.showsTokens, let usage = message.usage, !isUser {
                    UsageLine(message: message, usage: usage, cost: engine.cost(of: message)).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == "zuchat-citation" { return openCitation(String(url.absoluteString.dropFirst(16)), message) }
                return .systemAction
            })
            .sheet(isPresented: $showsText) { CopySheet(message: message) }
            .confirmation(
                "Regenerate", isPresented: $asksRegenerate, button: "Confirm", role: nil,
                message: "Are you sure you want to regenerate this message? All messages below this message will be deleted."
            ) { engine.regenerate(message.id, in: session) }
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

    @ViewBuilder private func content(_ group: Group, _ message: Message, _ isUser: Bool, _ display: Display) -> some View {
        switch group.kind {
        case .steps(let steps): StepsView(steps: steps, session: session, assistant: assistant, isWriting: isWriting)
        case .chart(let data): ChartCard(data: data)
        case .part(let part):
            switch part.kind {
            case .text(let text):
                let shown = text.applying(assistant.regexes, to: isUser ? .user : .assistant, visual: true)
                let isGrowing = isWriting && group.id == message.parts.count - 1
                if isUser {
                    bubble(isUser: true) { MarkdownView(text: shown) }
                        .onTapGesture(perform: edit)
                } else if display.replyBubble {
                    ForEach(Array((display.splitsBubbles ? Markdown.paragraphs(shown) : [shown]).enumerated()), id: \.offset) { _, text in
                        bubble(isUser: false) { MarkdownView(text: text, isWriting: isGrowing) }
                    }
                } else {
                    MarkdownView(text: shown, isWriting: isGrowing)
                }
            case .image(let url): PictureTile(url: url).frame(maxWidth: 300, alignment: isUser ? .trailing : .leading)
            case .video, .audio, .document: FileChip(part: part)
            default: EmptyView()
            }
        }
    }

    private func bubble(isUser: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .modifier(HugsText())
            .foregroundStyle(isUser ? theme.bubbleText : .primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(
                (isUser ? theme.bubble : theme.code).opacity(theme.bubbleOpacity),
                in: .rect(topLeadingRadius: isUser ? Corner.block : Corner.tail, bottomLeadingRadius: Corner.block, bottomTrailingRadius: Corner.block, topTrailingRadius: isUser ? Corner.tail : Corner.block)
            )
            .contentShape(.rect)
    }

    // MARK: Above and below

    @ViewBuilder private func header(_ message: Message, _ isUser: Bool, _ display: Display) -> some View {
        if isUser {
            if display.showsUserAvatar {
                let name = display.nickname.nonBlank ?? "User"
                HStack(spacing: 8) {
                    Text(name).font(.subheadline.weight(.semibold))
                    AvatarView(name: name, avatar: display.avatar, size: 32)
                }
            }
        } else {
            let model = message.modelID.flatMap(engine.settings.model)
            let name = assistant.usesOwnAvatar ? assistant.title : model?.title ?? message.modelName ?? message.modelSlug ?? ""
            if display.showsModelIcon || display.showsModelName, !name.isEmpty {
                HStack(spacing: 8) {
                    if display.showsModelIcon {
                        if assistant.usesOwnAvatar { AvatarView(name: assistant.title, avatar: assistant.avatar, size: 32) }
                        else { ModelIcon(name: model?.slug ?? message.modelSlug ?? name, size: 26) }
                    }
                    if display.showsModelName { Text(name).font(.subheadline.weight(.semibold)).lineLimit(1) }
                }
            }
        }
    }

    @ViewBuilder private func menu(_ message: Message) -> some View {
        let model = message.modelID.flatMap(engine.settings.model)?.title ?? message.modelName
        Section([message.createdAt.formatted(date: .abbreviated, time: .shortened), message.role == .assistant ? model : nil].compactMap { $0 }.joined(separator: " · ")) {
            Button("Copy", systemImage: "square.on.square") { copy(message) }
            Button("Select and Copy", systemImage: "selection.pin.in.out") { showsText = true }
            Button("Edit", systemImage: "pencil", action: edit)
            Button("Regenerate", systemImage: "arrow.clockwise") {
                if message.role == .user { asksRegenerate = true } else { engine.regenerate(message.id, in: session) }
            }
            Button("Create a fork", systemImage: "arrow.triangle.branch") { if let fork = engine.fork(message.id, in: session) { app.show(fork) } }
        }
        if node.messages.count > 1 {
            Section("Version \(node.selected + 1) of \(node.messages.count)") {
                Button("Previous version", systemImage: "chevron.left") { withAnimation { engine.select(node.selected - 1, of: node.id, in: session) } }.disabled(node.selected == 0)
                Button("Next version", systemImage: "chevron.right") { withAnimation { engine.select(node.selected + 1, of: node.id, in: session) } }
                    .disabled(node.selected == node.messages.count - 1)
            }
        }
        Section { Button("Delete", systemImage: "trash", role: .destructive, action: delete) }
    }

    // MARK: Doing

    private func copy(_ message: Message) {
        UIPasteboard.general.string = message.text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        app.say("Copied")
    }

    private func edit() {
        guard !session.isRunning else { return }
        app.edit(node.message)
    }

    private func delete() {
        guard !session.isRunning else { return app.say("Stop the reply before deleting messages") }
        withAnimation { engine.delete(node.message.id, in: session) }
    }

    private func openCitation(_ id: String, _ message: Message) -> OpenURLAction.Result {
        for tool in message.tools where tool.name == "search_web" {
            let items = (try? JSON(parsing: tool.outputText))?["items"].array ?? []
            if let url = items.first(where: { $0["id"].content == id })?["url"].string.flatMap(URL.init) { return .systemAction(url) }
        }
        return .discarded
    }
}

/// Text blocks fill the width they get; in a bubble they should be as wide as their text
private struct HugsText: ViewModifier {
    func body(content: Content) -> some View { Hugging { content } }

    private struct Hugging: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let view = subviews.first else { return .zero }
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
                .glassEffect(theme.glass.interactive(), in: .capsule)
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
                    .glassEffect(theme.glass.interactive(), in: .capsule)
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
                    Label("Context compressed", systemImage: "rectangle.compress.vertical").font(.caption.weight(.medium)).foregroundStyle(.secondary)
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
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                }
                .padding(14)
                .background(theme.code, in: .rect(cornerRadius: Corner.block))
            }
        }
    }
}

struct CopySheet: View {
    @Environment(\.dismiss) private var dismiss
    let message: Message

    var body: some View {
        NavigationStack {
            SelectableText(text: message.text.nonBlank ?? "No text content available to copy")
                .navigationTitle("Select and Copy")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Close", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Copy All", systemImage: "square.on.square") {
                            UIPasteboard.general.string = message.text
                            dismiss()
                        }
                    }
                }
        }
    }
}
