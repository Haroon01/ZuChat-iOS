import SwiftUI
import ZuChatCore

struct MessageList: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let session: Session
    let assistant: Assistant
    @State private var position = ScrollPosition()
    @State private var isAtBottom = true
    @State private var isMoving = false
    @State private var showsJumper = false
    @State private var height = 600.0
    /// The sent message that starts the last item
    @State private var turn: ID?
    @State private var questionHeight = 0.0
    /// Whether that message stays at the top while its reply grows below it
    @State private var isPinned = false
    @State private var asksPrompt = false
    @State private var visible: Set<ID> = []
    /// Keeps gliding to the end a little longer than the reply is written, as its text comes in later
    @State private var isSettling = false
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
        .id(node.id)
        .transition(.asymmetric(
            insertion: node.message.role == .user ? .offset(y: 70).combined(with: .scale(scale: 0.92, anchor: .bottomTrailing)).combined(with: .opacity) : .opacity,
            removal: .opacity
        ))
        .onScrollVisibilityChange(threshold: 0.01) { if $0 { visible.insert(node.id) } else { visible.remove(node.id) } }
    }

    @ViewBuilder private func ending(_ isRunning: Bool) -> some View {
        if isRunning {
            WaitingRow(status: session.status, isAlone: session.replyID == nil || session.chat.nodes.last?.message.isEmpty != false)
                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
        }
        if !isRunning, assistant.allowsChatPrompt {
            Button(session.chat.systemPrompt == nil ? "Set a system prompt for this chat" : "Edit this chat's system prompt", systemImage: "text.badge.star") {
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
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(nodes[..<start]) { row($0, nodes) }
                if start < nodes.count {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(nodes[start...]) { row($0, nodes) }
                        ending(isRunning)
                    }
                    .frame(minHeight: max(0, height - 40 + max(0, questionHeight - Self.peek)), alignment: .top)
                } else { ending(isRunning) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .animation(.smooth(duration: 0.42), value: stage)
            .background { Follower(isActive: glides) }
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(isAtBottom && !isPinned && !glides ? .bottom : .top, for: .sizeChanges)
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
                showsJumper = true
            }
        }
        .task(id: "\(showsJumper) \(isMoving)") {
            guard showsJumper, !isMoving else { return }
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { withAnimation { showsJumper = false } }
        }
        .onChange(of: nodes.count) { old, new in
            guard new > old, isRunning, let sent = nodes.last(where: { $0.message.role == .user && !$0.message.isCheckpoint }) else { return }
            if engine.settings.display.scrollMode == .pin {
                questionHeight = 0
                turn = sent.id
                isPinned = true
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
        .overlay(alignment: engine.settings.display.jumperOnLeft ? .leading : .trailing) {
            if showsJumper, engine.settings.display.showsJumper, nodes.count > 1 {
                jumper(nodes, reader).transition(.move(edge: engine.settings.display.jumperOnLeft ? .leading : .trailing).combined(with: .opacity))
            }
        }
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

    private func jumper(_ nodes: [Node], _ reader: ScrollViewProxy) -> some View {
        GlassEffectContainer(spacing: 6) {
            VStack(spacing: 6) {
                jump("Scroll to top", "chevron.up.2") { position.scrollTo(edge: .top) }
                jump("Previous message", "chevron.up") { step(-1, nodes, reader) }
                jump("Next message", "chevron.down") { step(1, nodes, reader) }
                jump("Scroll to bottom", "chevron.down.2") { isAtBottom = true; settle() }
            }
        }
        .padding(8)
    }

    private func jump(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol) {
            isPinned = false
            isAtBottom = false
            isSettling = false
            withAnimation(.smooth, action)
        }
        .labelStyle(.iconOnly)
        .font(.footnote.weight(.semibold))
        .frame(width: 40, height: 40)
        .contentShape(.circle)
        .buttonStyle(.plain)
        .glassEffect(theme.glass.interactive(), in: .circle)
    }

    private func step(_ by: Int, _ nodes: [Node], _ reader: ScrollViewProxy) {
        guard let first = nodes.firstIndex(where: { visible.contains($0.id) }) else { return }
        reader.scrollTo(nodes[min(max(first + by, 0), nodes.count - 1)].id, anchor: .top)
    }
}

/// Shown under a reply while it is being written
private struct WaitingRow: View {
    @Environment(\.theme) private var theme
    let status: String?
    /// Nothing of the reply is there yet
    let isAlone: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "ellipsis")
                .font(.title2.weight(.bold))
                .foregroundStyle(theme.accent)
                .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeating)
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary).transition(.opacity) }
        }
        .frame(height: 28)
        .padding(.horizontal, isAlone ? 16 : 0)
        .padding(.vertical, isAlone ? 6 : 0)
        .glassEffect(isAlone ? theme.glass : .identity, in: .capsule)
        .animation(.smooth, value: isAlone)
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
