import SwiftUI
import ZuChatCore

/// Thinking and tool calls: a card with a line for each step, or plain lines of text
struct StepsView: View {
    @Environment(\.chatScroll) private var scroll
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let steps: [Part]
    let session: Session
    let assistant: Assistant
    let isWriting: Bool
    /// In the bubble of its reply
    let isInside: Bool
    @State private var showsAll = false

    var body: some View {
        let isCard = engine.settings.display.thinkingStyle == .card
        let pendingAt = steps.firstIndex { $0.tool?.isPending == true }
        let pending = pendingAt.map { steps.count - $0 } ?? 0
        let shown = steps.count == 1 ? 1 : pending
        let hidden = showsAll ? 0 : max(0, steps.count - shown)
        VStack(alignment: .leading, spacing: 2) {
            if steps.count > max(shown, 1) {
                Button { toggle { showsAll.toggle() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "list.bullet.indent").frame(width: 20)
                        summary
                        Spacer(minLength: 12)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).rotationEffect(.degrees(showsAll ? 180 : 0))
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.quiet)
                    .modifier(Bar(isCard: isCard))
                }
                .buttonStyle(.plain)
            }
            ForEach(Array(steps.enumerated()).dropFirst(hidden), id: \.offset) { index, step in
                switch step.kind {
                case .reasoning(let reasoning): ThinkingStep(reasoning: reasoning, assistant: assistant, isCard: isCard)
                case .tool(let tool):
                    if tool.name == LocalTools.askUser {
                        QuestionStep(tool: tool, isCard: isCard) { engine.decide(.answered($0), tool: tool.id, in: session) }
                    } else if tool.name == Proposal.toolName {
                        ProposalStep(tool: tool, isCard: isCard) { engine.decide($0, tool: tool.id, in: session) }
                    } else {
                        ToolStep(tool: tool, isRunning: isWriting && !tool.isExecuted, isCard: isCard) { engine.decide($0, tool: tool.id, in: session) }
                    }
                case .serverTool(let tool):
                    StepRow(symbol: tool.status == "failed" ? "exclamationmark.circle" : "wrench.and.screwdriver", isRunning: !tool.isFinished, title: "Called tool \(tool.name)", isCard: isCard)
                case .notice(let title, let text): StepRow(symbol: "bell", title: title, detail: text, isCard: isCard)
                default: EmptyView()
                }
            }
        }
        .padding(.horizontal, isCard ? 14 : 0)
        .padding(.vertical, isCard ? 1 : 0)
        // What closes is cut off at the edge of the card while the card shrinks
        .clipShape(.rect(cornerRadius: !isCard ? 0 : isInside ? 14 : Corner.block))
        .background(isCard ? AnyShapeStyle(Color.primary.opacity(0.06)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: isInside ? 14 : Corner.block))
    }

    private func toggle(_ change: @escaping () -> Void) {
        scroll?.stay()
        // Once the list knows
        Task { withAnimation(.snappy, change) }
    }

    @ViewBuilder private var summary: some View {
        if isWriting, let last = steps.last, let title = Self.active(last) {
            Text(title).lineLimit(1).contentTransition(.opacity)
        } else {
            Text(finished)
        }
    }

    private static func active(_ step: Part) -> String? {
        if let reasoning = step.reasoning, reasoning.finishedAt == nil { return ThinkingStep.heading(reasoning.text) ?? "Thinking…" }
        if let tool = step.tool, !tool.isExecuted, !tool.isPending { return ToolStep.title(tool) }
        return nil
    }

    private var finished: String {
        let seconds = steps.compactMap(\.reasoning).reduce(0.0) { $0 + ($1.finishedAt?.timeIntervalSince($1.createdAt) ?? 0) }
        let tools = steps.count { $0.tool != nil || $0.serverTool != nil }
        var parts: [String] = []
        if steps.contains(where: { $0.reasoning != nil }) { parts.append(ThinkingStep.duration(seconds)) }
        if tools > 0 { parts.append("Tools used: \(tools)") }
        return parts.isEmpty ? "Steps: \(steps.count)" : parts.joined(separator: " · ")
    }
}

/// The whole width of the card can be tapped, also its edges
struct Bar: ViewModifier {
    let isCard: Bool
    func body(content: Content) -> some View {
        let edge = isCard ? 14.0 : 0
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, isCard ? 11 : 8)
            .padding(.horizontal, edge)
            .contentShape(.rect)
            .padding(.horizontal, -edge)
    }
}

/// The line of a step: icon, title and what is on its right
struct StepRow<Extra: View>: View {
    let symbol: String
    var isRunning = false
    let title: String
    var detail: String?
    let isCard: Bool
    @ViewBuilder var extra: Extra
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .frame(width: 20)
                    .symbolEffect(.pulse, options: .repeating, isActive: isRunning)
                Text(title).lineLimit(1).monospacedDigit().contentTransition(.opacity)
                extra
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(theme.quiet)
            if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary).padding(.leading, 28) }
        }
        .modifier(Bar(isCard: isCard))
    }
}

extension StepRow where Extra == EmptyView {
    init(symbol: String, isRunning: Bool = false, title: String, detail: String? = nil, isCard: Bool) {
        self.init(symbol: symbol, isRunning: isRunning, title: title, detail: detail, isCard: isCard) { EmptyView() }
    }
}

struct ThinkingStep: View {
    @Environment(\.chatScroll) private var scroll
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let reasoning: Reasoning
    let assistant: Assistant
    let isCard: Bool
    @State private var isOpen: Bool?

    var body: some View {
        let isThinking = reasoning.finishedAt == nil
        let isLong = isOpen ?? false
        VStack(alignment: .leading, spacing: 4) {
            Button { toggle { isOpen = !isLong } } label: {
                TimelineView(.periodic(from: .now, by: isThinking ? 0.1 : 3600)) { time in
                    let seconds = (reasoning.finishedAt ?? time.date).timeIntervalSince(reasoning.createdAt)
                    let heading = isThinking ? Self.heading(reasoning.text) : nil
                    StepRow(symbol: "lightbulb", isRunning: isThinking, title: heading ?? Self.duration(seconds), isCard: isCard) {
                        if heading != nil { Text(String(format: "%.1fs", seconds)).font(.caption.monospacedDigit()) }
                        Spacer(minLength: 12)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).rotationEffect(.degrees(isLong ? 180 : 0))
                    }
                }
            }
            .buttonStyle(.plain)
            if isLong {
                MarkdownView(text: shown, isWriting: isThinking, scale: 0.86)
                    .foregroundStyle(theme.quiet)
                    .padding(.leading, 28)
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
    }

    private func toggle(_ change: @escaping () -> Void) {
        scroll?.stay()
        // Once the list knows
        Task { withAnimation(.snappy, change) }
    }

    private var shown: String { reasoning.text.applying(assistant.regexes, to: .assistant, visual: true) }

    static func duration(_ seconds: Double) -> String { seconds < 0.05 ? "Thought for a moment" : String(format: "Thought for %.1f seconds", seconds) }

    /// Some models give each part of their thinking a bold heading
    static func heading(_ text: String) -> String? {
        text.split(separator: "\n").last { $0.hasPrefix("**") && $0.trimmed(suffix: "**") != nil }.flatMap { $0.trimmed(suffix: "**") }
    }
}

private extension Substring {
    func trimmed(suffix: String) -> String? {
        let line = String(self).trimmed
        guard line.count > 4, line.hasSuffix(suffix) else { return nil }
        return String(line.dropFirst(2).dropLast(2))
    }
}

private struct ToolStep: View {
    @Environment(\.theme) private var theme
    let tool: ToolCall
    let isRunning: Bool
    let isCard: Bool
    let onDecide: (Approval) -> Void
    @State private var showsResult = false
    @State private var asksReason = false
    @State private var reason = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Button { showsResult = true } label: {
                    StepRow(symbol: hasFailed ? "exclamationmark.circle" : Self.symbol(tool), isRunning: isRunning, title: Self.title(tool), detail: isCard ? summary : nil, isCard: isCard) {
                        if let start = tool.startedAt, let end = tool.finishedAt, end.timeIntervalSince(start) >= 0.1 {
                            Text(String(format: "%.1fs", end.timeIntervalSince(start))).font(.caption.monospacedDigit())
                        }
                    }
                }
                .buttonStyle(.plain)
                if tool.isPending {
                    Spacer()
                    Button("Deny", systemImage: "xmark") { reason = ""; asksReason = true }
                    Button("Approve", systemImage: "checkmark") { onDecide(.approved) }
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            if case .denied(let reason) = tool.approval {
                Text("Denied" + (reason.nonBlank.map { ": \($0)" } ?? "")).font(.footnote).foregroundStyle(.red).padding(.leading, 28)
            }
            let pictures = tool.output.compactMap(\.imageURL)
            if !pictures.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) { HStack { ForEach(pictures, id: \.self) { PictureTile(url: $0, side: 90) } } }
            }
        }
        .glassPanel(isPresented: $showsResult) { ToolSheet(tool: tool) }
        .alert("Deny This Tool?", isPresented: $asksReason) {
            TextField("Reason (optional)", text: $reason)
            Button("Cancel", role: .cancel) {}
            Button("Deny", role: .destructive) { onDecide(.denied(reason)) }
        }
    }

    private var output: JSON { (try? JSON(parsing: tool.outputText)) ?? .null }

    private var hasFailed: Bool {
        if case .denied = tool.approval { return true }
        return !output["error"].isNull
    }

    private var summary: String? {
        guard tool.isExecuted else { return nil }
        if let error = output["error"].content { return String(error.prefix(160)) }
        switch tool.name {
        case "eval_javascript": return output["result"].content.map { String($0.prefix(160)) }
        case "calendar_query", "search_web", "conversation_search":
            for key in ["events", "items", "results"] { if let list = output[key].array { return "\(list.count) results" } }
            return output.array.map { "\($0.count) results" }
        default: return nil
        }
    }

    static func title(_ tool: ToolCall) -> String {
        let input = tool.arguments
        return switch tool.name {
        case "memory_read": "Read memory"
        case "memory_list": "Listed memories"
        case "memory_write": input["if_version"].string == "new" ? "Created memory" : "Updated memory"
        case "memory_str_replace", "memory_append": "Updated memory"
        case "memory_delete": "Deleted memory"
        case "search_web": "Search web: \(input["query"].string ?? "")"
        case "scrape_web": "Scrape web page"
        case "get_time_info": "Get time info"
        case "clipboard_tool": input["action"].string == "write" ? "Write clipboard" : "Read clipboard"
        case "eval_javascript": "Run JavaScript"
        case "recent_chats": "View recent chats"
        case "conversation_search": "Search history: \(input["query"].string ?? "")"
        case "calendar_query": "Query calendar events"
        case "calendar_create": "Create event: \(input["title"].string ?? "")"
        case Proposal.toolName: ProposalStep.title(Proposal(input), Proposal.outcome(of: tool))
        case LocalTools.chart: "Display chart" + (input["title"].string.map { ": \($0)" } ?? "")
        default: "Called tool \(tool.name)"
        }
    }

    private static func symbol(_ tool: ToolCall) -> String {
        switch tool.name {
        case let name where name.hasPrefix("memory"): "brain"
        case let name where name.hasPrefix("calendar"): "calendar"
        case "search_web", "scrape_web": "globe"
        case "get_time_info": "clock"
        case "clipboard_tool": "clipboard"
        case "eval_javascript": "curlybraces"
        case "recent_chats", "conversation_search": "clock.arrow.circlepath"
        case LocalTools.chart: "chart.xyaxis.line"
        default: "wrench.and.screwdriver"
        }
    }
}

private struct ToolSheet: View {
    let tool: ToolCall

    var body: some View {
        VStack(spacing: 0) {
            PanelTitle(ToolStep.title(tool)).lineLimit(1).padding(.horizontal, 20)
            PanelList(limit: 520) {
                VStack(alignment: .leading, spacing: 18) {
                    block("Input", tool.name == "eval_javascript" ? tool.arguments["code"].string : nil, tool.input, "javascript")
                    if tool.isExecuted { block("Result", nil, tool.outputText, "json") }
                }
            }
        }
    }

    @ViewBuilder private func block(_ title: String, _ code: String?, _ raw: String, _ language: String) -> some View {
        Text(title).font(.headline)
        if let code { CodeBlock(code: code, language: language) } else { CodeBlock(code: Self.pretty(raw), language: "json") }
    }

    private static func pretty(_ text: String) -> String {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed), JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return text }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Questions of the assistant, answered in the chat: a card for each, and one with all answers before they are sent
private struct QuestionStep: View {
    @Environment(\.chatScroll) private var scroll
    @Environment(\.theme) private var theme
    let tool: ToolCall
    let isCard: Bool
    let onAnswer: (String) -> Void
    @State private var cards: QuestionCards
    @State private var isOpen: Bool?
    @FocusState private var isWriting: Bool

    init(tool: ToolCall, isCard: Bool, onAnswer: @escaping (String) -> Void) {
        self.tool = tool
        self.isCard = isCard
        self.onAnswer = onAnswer
        _cards = State(initialValue: QuestionCards(tool.arguments))
    }

    private func toggle(_ change: @escaping () -> Void) {
        scroll?.stay()
        // Once the list knows
        Task { withAnimation(.snappy, change) }
    }

    var body: some View {
        let questions = Question.list(tool.arguments)
        let isShown = isOpen ?? (isCard || tool.isPending)
        VStack(alignment: .leading, spacing: 10) {
            Button { toggle { isOpen = !isShown } } label: {
                StepRow(symbol: "questionmark.bubble", isRunning: !tool.isExecuted && !tool.isPending, title: title(questions, isShown), isCard: isCard)
            }
            .buttonStyle(.plain)
            if isShown, !questions.isEmpty {
                if tool.isPending {
                    if let question = cards.question { card(question).id(question.id).transition(.opacity) } else { answers.transition(.opacity) }
                } else {
                    ForEach(questions) { question in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(question.text).font(.subheadline.weight(.medium))
                            if case .answered(let text) = tool.approval { line(QuestionCards.answer(question, in: text)) }
                        }
                    }
                }
            }
        }
        .padding(.bottom, isShown ? 10 : 0)
        // They can arrive piece by piece
        .onChange(of: questions) { if cards.questions != questions { cards = QuestionCards(tool.arguments) } }
    }

    private func title(_ questions: [Question], _ isShown: Bool) -> String {
        switch questions.count {
        case 0: "…"
        case 1: isShown ? "Question" : questions[0].text
        default: "\(questions.count) questions"
        }
    }

    private func line(_ answer: String?) -> some View {
        Text(answer ?? "Skipped").font(.subheadline).italic(answer == nil).foregroundStyle(.secondary)
    }

    // MARK: One question

    @ViewBuilder private func card(_ question: Question) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if cards.questions.count > 1 { Text("\(cards.step + 1) of \(cards.questions.count)").font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(.secondary) }
            Text(question.text).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                ForEach(question.options, id: \.self) { option in
                    choice(option, isPicked: cards.isPicked(option, question), isMany: question.kind == .multi) { toggle { cards.pick(option, question) } }
                }
                if !question.options.isEmpty, question.isOpen {
                    choice("Something else…", isPicked: cards.showsField(question), isMany: question.kind == .multi) {
                        let opens = !cards.showsField(question)
                        toggle { cards.writeOther(question) }
                        guard opens else { return }
                        Task {
                            // Once the field is there
                            try? await Task.sleep(for: .milliseconds(120))
                            isWriting = true
                        }
                    }
                }
            }
            if cards.showsField(question) {
                TextField("Answer", text: Binding { cards.text(question) } set: { cards.write($0, question) }, axis: .vertical)
                    .focused($isWriting)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.background.opacity(0.6), in: .rect(cornerRadius: 16))
            }
            HStack(spacing: 10) {
                if cards.step > 0 { back }
                Spacer(minLength: 0)
                Button("Skip") { move { cards.skip() } }.buttonStyle(.bordered)
                if cards.needsNext(question) { Button("Next") { move { cards.next() } }.buttonStyle(.borderedProminent).disabled(!cards.canGoOn(question)) }
            }
            .buttonBorderShape(.capsule)
            .font(.subheadline.weight(.medium))
            .padding(.top, 2)
        }
    }

    private func move(_ change: @escaping () -> Void) {
        isWriting = false
        toggle(change)
    }

    private var back: some View { Button("Back") { move { cards.back() } }.buttonStyle(.bordered) }

    private func choice(_ text: String, isPicked: Bool, isMany: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(text).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if isPicked || isMany { Image(systemName: isPicked ? "checkmark.circle.fill" : "circle").foregroundStyle(isPicked ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.tertiary)).accessibilityHidden(true) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(.background.opacity(0.6), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    // MARK: All answers

    private var answers: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(cards.questions.count == 1 ? "Your Answer" : "Your Answers").font(.body.weight(.semibold))
            ForEach(cards.questions) { question in
                Button { toggle { cards.change(question) } } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(question.text).font(.footnote).foregroundStyle(.secondary)
                            Text(cards.answer(question) ?? "Skipped").font(.subheadline.weight(.medium)).italic(cards.isSkipped(question))
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "pencil").font(.footnote).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Changes the answer")
            }
            HStack(spacing: 10) {
                back
                Spacer(minLength: 0)
                Button { onAnswer(cards.result) } label: { Label(cards.questions.count == 1 ? "Send Answer" : "Send Answers", systemImage: "checkmark") }.buttonStyle(.borderedProminent)
            }
            .buttonBorderShape(.capsule)
            .font(.subheadline.weight(.medium))
        }
    }
}

/// Puts views next to each other and starts a new line when one is full
struct FlowLayout: Layout {
    var spacing = 8.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: places.map { $0.maxX }.max() ?? 0, height: places.map { $0.maxY }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, arrange(bounds.width, subviews)) {
            view.place(at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size))
        }
    }

    private func arrange(_ width: Double, _ subviews: Subviews) -> [CGRect] {
        var places: [CGRect] = [], x = 0.0, y = 0.0, tallest = 0.0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += tallest + spacing
                tallest = 0
            }
            places.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            tallest = max(tallest, size.height)
        }
        return places
    }
}
