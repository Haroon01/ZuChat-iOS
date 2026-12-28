import SwiftUI
import ZuChatCore

struct MessageList: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let session: Session
    let assistant: Assistant
    let motion: BoxMotion
    @State private var isAtBottom = true
    @State private var isMoving = false
    @State private var height = 600.0
    /// The sent message that starts the last item
    @State private var turn: ID?
    @State private var questionHeight = 0.0
    /// Whether that message stays at the top while its reply grows below it
    @State private var isPinned = false
    /// Keeps free space below a short reply, so that its question can stay at the top
    @State private var fills = false
    /// Where the last message ends
    @State private var tail = Place()
    @State private var asksPrompt = false
    /// Keeps gliding to the end a little longer than the reply is written, as its text comes in later
    @State private var isSettling = false
    @State private var jumps = 0
    @State private var settles = 0

    /// This much of a long sent message stays in view
    private static let peek = 120.0

    private func row(_ node: Node, _ nodes: [Node]) -> some View {
        let isLast = node.id == nodes.last?.id, isQuestion = node.id == turn
        return MessageRow(
            node: node, session: session, assistant: assistant,
            isWriting: session.isRunning && isLast && !session.isCompressing, isLast: isLast
        )
        .overlay(alignment: .bottom) {
            if isQuestion { Color.clear.frame(height: min(Self.peek, max(1, questionHeight))).id("question").allowsHitTesting(false) }
        }
        .onGeometryChange(for: Double.self) { isQuestion ? $0.size.height : 0 } action: { if $0 > 0 { questionHeight = $0 } }
        .modifier(Peeking(peek: app.peek, date: node.message.createdAt))
        .id(node.id)
        .transition(.asymmetric(
            insertion: node.message.role == .user ? .offset(y: 70).combined(with: .scale(scale: 0.92, anchor: .bottomTrailing)).combined(with: .opacity) : .identity,
            removal: .opacity
        ))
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

    @ViewBuilder private func ending(_ isRunning: Bool) -> some View {
        if isRunning, !isReading, !hasDots {
            Group {
                if startsReply {
                    // Looks as the reply will at first, which then takes its place
                    MessageRow(node: Node(Message(id: "waiting", role: .assistant, parts: [], modelID: engine.settings.model(of: session.chat)?.id)), session: session, assistant: assistant, isWriting: true, isLast: true)
                } else { WaitingRow(status: session.status) }
            }
            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.6, anchor: .bottomLeading)), removal: startsReply ? .identity : .opacity))
        }
        if !isRunning, assistant.allowsChatPrompt {
            Button(session.chat.systemPrompt == nil ? "Set a system prompt for this chat" : "Edit this chat's system prompt", systemImage: "text.quote") {
                asksPrompt = true
            }
            .font(.footnote.weight(.medium))
            .buttonStyle(.glass)
            .frame(maxWidth: .infinity)
        }
    }

    /// Changes when something appears, ends or goes, but not while text grows. Each change is animated.
    private struct Stage: Hashable {
        var isRunning: Bool
        var count: Int
        var parts: [Int]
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
        return Stage(isRunning: session.isRunning, count: session.chat.nodes.count, parts: parts)
    }

    private func settle() {
        isSettling = true
        settles += 1
    }

    var body: some View {
        let nodes = session.chat.nodes
        let glides = (session.isRunning || isSettling) && isAtBottom && !isPinned
        let isRunning = session.isRunning
        // The last question and its reply are one item, at least as tall as the screen, so that the question can stay at the top
        let start = turn.flatMap { id in nodes.firstIndex { $0.id == id } } ?? nodes.count
        ScrollViewReader { reader in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Bubble.gap) {
                ForEach(nodes[..<start]) { row($0, nodes) }
                if start < nodes.count {
                    VStack(alignment: .leading, spacing: Bubble.gap) {
                        ForEach(nodes[start...]) { row($0, nodes) }
                        ending(isRunning)
                    }
                    .background(alignment: .bottom) { PlaceReader(place: tail).frame(height: 1) }
                    .frame(minHeight: !fills ? 0 : max(0, height - 40 + max(0, questionHeight - Self.peek)), alignment: .top)
                } else { ending(isRunning) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .animation(.smooth(duration: 0.42), value: stage)
            .background { RidesBox(motion: motion, isActive: glides, jumps: jumps, isPinned: isPinned, isEmpty: nodes.isEmpty, tail: tail) }
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(isAtBottom && !isPinned && !glides && !isMoving ? .bottom : .top, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .top)
        // The message box is glass, which needs to see the chat as it is
        .scrollEdgeEffectHidden(true, for: .bottom)
        .onScrollGeometryChange(for: Bool.self) { space in
            space.contentOffset.y + space.containerSize.height >= space.contentSize.height + space.contentInsets.bottom - 40
        } action: { _, new in
            // Only a finger lets go of the end; a growing reply does not
            if new { isAtBottom = true } else if isMoving { isAtBottom = false }
        }
        .onScrollGeometryChange(for: Double.self) { $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom } action: {
            height = $1
            // The screen grows when the keyboard closes after sending
            if isPinned { Task { withAnimation(.smooth(duration: 0.3)) { reader.scrollTo("question", anchor: .top) } } }
        }
        .onScrollPhaseChange { _, phase, space in
            isMoving = phase == .interacting || phase == .decelerating
            if phase == .interacting {
                isPinned = false
                let end = space.geometry.contentSize.height + space.geometry.contentInsets.bottom
                isAtBottom = space.geometry.contentOffset.y + space.geometry.containerSize.height >= end - 40
            }
            // Whoever moves the chat no longer wants the free space
            if phase == .idle, fills, !isPinned { withAnimation(.smooth(duration: 0.35)) { fills = false } }
        }
        .onChange(of: nodes.count) { old, new in
            guard new > old, isRunning, let sent = nodes.last(where: { $0.message.role == .user && !$0.message.isCheckpoint }) else { return }
            if engine.settings.display.scrollMode == .pin {
                questionHeight = 0
                turn = sent.id
                isPinned = true
                fills = true
                Task {
                    // The new item has to be laid out before it can be scrolled to
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(.smooth(duration: 0.45)) { reader.scrollTo("question", anchor: .top) }
                    try? await Task.sleep(for: .milliseconds(600))
                    if isPinned { withAnimation(.smooth(duration: 0.3)) { reader.scrollTo("question", anchor: .top) } }
                }
            } else if new == old + 1, nodes.last?.message.role == .user {
                isAtBottom = true
            }
        }
        .onChange(of: isRunning) { settle() }
        .task(id: settles) {
            guard isSettling else { return }
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { isSettling = false }
        }
        .task {
            guard let target = app.target, let node = nodes.first(where: { $0.messages.contains { $0.id == target } }) else { return }
            app.target = nil
            isAtBottom = false
            // The list needs to be on screen before it can move
            try? await Task.sleep(for: .milliseconds(120))
            reader.scrollTo(node.id, anchor: .top)
        }
        // Read there and not here, as this whole list would be done again
        .background {
            Listener(motion: motion) {
                guard fills else { return }
                // The box has pushed the free space away, which can go once everything is in its place
                isPinned = false
                isAtBottom = true
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !isPinned { fills = false }
                }
            } onJump: {
                // Also while the chat still rolls from a flick, which would let go of the end again
                isMoving = false
                isPinned = false
                isAtBottom = true
                jumps += 1
                settle()
            }
        }
        // What is opened by hand grows downwards, away from the finger
        .environment(\.staysInPlace) {
            isAtBottom = false
            isSettling = false
        }
        .overlay {
            if nodes.isEmpty, !isRunning { Text("New chat").font(.subheadline).foregroundStyle(.tertiary).allowsHitTesting(false).transition(.opacity) }
        }
        .animation(.smooth(duration: 0.3), value: nodes.isEmpty)
        .sensoryFeedback(trigger: session.chat.nodes.last?.message.text.count ?? 0) { old, new in
            engine.settings.display.haptics && isRunning && new > old ? .impact(flexibility: .soft, intensity: 0.4) : nil
        }
        .sheet(isPresented: $asksPrompt) {
            TextEditorSheet(title: "Conversation system prompt", text: session.chat.systemPrompt ?? "", prompt: assistant.systemPrompt.nonBlank ?? "System prompt") {
                engine.setPrompt($0, in: session)
            }
        }
        }
    }
}

/// Hears of the keyboard and the arrow for the list
private struct Listener: View {
    let motion: BoxMotion
    let onKeyboard: () -> Void
    let onJump: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: motion.reserved) { if motion.reserved > 0 { onKeyboard() } }
            .onChange(of: motion.jumps) { onJump() }
    }
}

extension EnvironmentValues {
    /// Keeps the chat where it is while something in it opens or closes
    @Entry var staysInPlace: @MainActor () -> Void = {}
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
