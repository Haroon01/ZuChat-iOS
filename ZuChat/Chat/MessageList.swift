import SwiftUI
import ZuChatCore

/// The messages of a chat. Where they are on screen is up to the scroll view they lie in.
struct MessageList: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let session: Session
    let motion: BoxMotion
    let scroll: ChatScroll
    @State private var asksPrompt = false

    private func row(_ node: Node, _ nodes: [Node], _ assistant: Assistant) -> some View {
        let isLast = node.id == nodes.last?.id
        return MessageRow(
            node: node, session: session, assistant: assistant,
            isWriting: session.isRunning && isLast && !session.isCompressing, isLast: isLast
        )
        .modifier(Peeking(peek: app.peek, date: node.message.createdAt))
        .transition(.asymmetric(
            // A message from the box flies to its place
            insertion: node.message.role == .user && motion.flying != node.id ? .offset(y: 70).combined(with: .scale(scale: 0.92, anchor: .bottomTrailing)).combined(with: .opacity) : .identity,
            removal: .opacity
        ))
        .layoutValue(key: RowID.self, value: node.id)
    }

    /// Text of the reply is coming in, which takes the place of the dots
    private var isReading: Bool {
        guard session.replyID != nil, !session.isCompressing, let last = session.chat.nodes.last?.message, last.role == .assistant, let part = last.parts.last, case .text(let text) = part.kind else { return false }
        return !text.isBlank
    }

    /// There is no reply yet
    private var startsReply: Bool {
        let display = engine.settings.display
        return !session.isCompressing && display.replyBubble && !display.splitsBubbles && session.chat.nodes.last?.message.role == .user
    }

    /// The reply shows the dots in its own bubble
    private var hasDots: Bool {
        guard !session.isCompressing, let last = session.chat.nodes.last?.message else { return false }
        return MessageRow.waits(last, engine.settings.display)
    }

    @ViewBuilder private func ending(_ isRunning: Bool, _ assistant: Assistant) -> some View {
        if isRunning, !isReading, !hasDots {
            Group {
                if startsReply {
                    // Looks as the reply will at first, which then takes its place
                    MessageRow(node: Node(Message(id: "waiting", role: .assistant, parts: [], modelID: engine.model(of: session.chat)?.id)), session: session, assistant: assistant, isWriting: true, isLast: true)
                } else { WaitingRow(status: session.status) }
            }
            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.6, anchor: .bottomLeading)), removal: startsReply ? .identity : .opacity))
        }
        // Where the reply would be, unless there is one already, which then has it below
        if !isRunning, let failure = engine.failedReply(in: session.id), !session.chat.nodes.contains(where: { $0.id == failure.nodeID }) {
            FailedReply(failure: failure, session: session).transition(.opacity)
        }
        if !isRunning, assistant.allowsChatPrompt {
            Button(session.chat.systemPrompt == nil ? "Set a system prompt for this chat" : "Edit this chat's system prompt", systemImage: "text.quote") {
                asksPrompt = true
            }
            .font(.footnote.weight(.medium))
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .frame(maxWidth: .infinity)
        }
    }

    /// Changes when something appears, ends or goes, but not while text grows. Each change is animated.
    private struct Stage: Hashable {
        var isRunning: Bool
        var count: Int
        var parts: [Int]
        var failure: ID?
    }

    private var stage: Stage {
        let last = session.chat.nodes.last?.message
        let parts = (last?.parts ?? []).map { part in
            switch part.kind {
            case .reasoning(let reasoning): (reasoning.finishedAt == nil ? 1 : 2) + (reasoning.text.isBlank ? 0 : 2)
            case .tool(let tool): tool.isExecuted ? 6 : tool.isPending ? 7 : 8
            case .serverTool(let tool): tool.isFinished ? 9 : 10
            default: part.isVisible ? 11 : 12
            }
        }
        return Stage(isRunning: session.isRunning, count: session.chat.nodes.count, parts: parts, failure: engine.failedReply(in: session.id)?.id)
    }

    var body: some View {
        let nodes = session.chat.nodes, isRunning = session.isRunning
        let assistant = engine.settings.assistant(session.chat.assistantID)
        RowStack(places: scroll.places) {
            ForEach(nodes.dropFirst(min(scroll.shelf.hidden, max(0, nodes.count - 1)))) { row($0, nodes, assistant) }
            ending(isRunning, assistant)
        }
        .animation(.smooth(duration: 0.42), value: stage)
        .coordinateSpace(.named(RowStack.space))
        .onGeometryChange(for: Double.self) { $0.size.height } action: { _ in scroll.grew() }
        // Never taller than the view it is in, which has its new height only a moment after the rows: iOS centres what is too tall, and the whole
        // chat jumped by half of what was opened
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onChange(of: nodes.count) { old, new in
            guard new > old, let sent = nodes.last(where: { $0.message.role == .user && !$0.message.isCheckpoint }) else { return }
            if engine.settings.display.scrollMode == .pin, isRunning {
                // Comes twice, for the message and for its reply
                if pinned != sent.id { scroll.sent(sent.id, pins: true) }
                pinned = sent.id
            } else if nodes.last?.message.role == .user { scroll.sent(sent.id, pins: false) }
        }
        .onChange(of: isRunning, initial: true) { scroll.runs(isRunning) }
        .onChange(of: nodes.isEmpty && !isRunning, initial: true) { _, isEmpty in motion.stage?.shows(empty: isEmpty) }
        .task {
            app.opened(session)
            guard let target = app.target, let index = nodes.firstIndex(where: { $0.messages.contains { $0.id == target } }) else { return }
            app.target = nil
            scroll.show(nodes[index].id, at: index)
        }
        // Read there and not here, as this whole list would be done again
        .background { Listener(motion: motion) { scroll.jump() } }
        .autocorrectionDisabled(engine.settings.usesPrivateKeyboard(for: assistant.id))
        .environment(\.motion, motion)
        .environment(\.chatScroll, scroll)
        .sheet(isPresented: $asksPrompt) {
            TextEditorSheet(title: "Conversation system prompt", text: session.chat.systemPrompt ?? "", prompt: assistant.systemPrompt.nonBlank ?? "System prompt") {
                engine.setPrompt($0, in: session)
            }
        }
    }

    /// The sent message that was put at the top last
    @State private var pinned: ID?
}

/// Hears of the arrow for the list
private struct Listener: View {
    let motion: BoxMotion
    let onJump: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: motion.jumps) { onJump() }
    }
}

/// Leads back to the end of the chat. Lies on the message box and moves with it.
struct EndArrow: View {
    @Environment(\.theme) private var theme
    let motion: BoxMotion
    let glass: Namespace.ID

    var body: some View {
        ZStack {
            if motion.showsEnd {
                Button("Scroll to bottom", systemImage: "arrow.down") { motion.jump() }
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .glassButton(theme.glass, .circle)
                    .controlSize(.large)
                    .glassEffectID("arrow", in: glass)
            }
        }
        .animation(.spring(duration: 0.42, bounce: 0.3), value: motion.showsEnd)
    }
}

/// Shown while the model thinks or works
private struct WaitingRow: View {
    let status: String?

    var body: some View {
        HStack(spacing: 10) {
            TypingBubble()
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary).transition(.opacity) }
        }
        .animation(.smooth, value: status)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status ?? "Generating")
    }
}

/// A full-screen place to write longer text
struct TextEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @State var text: String
    var prompt = ""
    let onSave: (String) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($isFocused)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty { Text(prompt).foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                }
                .padding(.horizontal, 14)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", systemImage: "checkmark") {
                            onSave(text)
                            dismiss()
                        }
                    }
                }
                .onAppear { isFocused = true }
        }
        .interactiveDismissDisabled()
    }
}
