import SwiftUI
import ZuChatCore

struct MessageList: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let session: Session
    let assistant: Assistant
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var isAtBottom = true
    @State private var isMoving = false
    @State private var showsJumper = false
    @State private var height = 600.0
    /// The sent message that stays at the top while its reply grows below it
    @State private var pinned: ID?
    @State private var asksPrompt = false
    @State private var visible: Set<ID> = []

    var body: some View {
        let nodes = session.chat.nodes
        let isRunning = session.isRunning
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(nodes) { node in
                    let isLast = node.id == nodes.last?.id
                    MessageRow(
                        node: node, session: session, assistant: assistant,
                        isWriting: isRunning && isLast && !session.isCompressing, isLast: isLast
                    )
                    .id(node.id)
                    .onScrollVisibilityChange(threshold: 0.01) { if $0 { visible.insert(node.id) } else { visible.remove(node.id) } }
                }
                if isRunning { WaitingRow(status: session.status) }
                if !isRunning, assistant.allowsChatPrompt {
                    Button(session.chat.systemPrompt == nil ? "Set a system prompt for this chat" : "Edit this chat's system prompt", systemImage: "text.badge.star") {
                        asksPrompt = true
                    }
                    .font(.footnote.weight(.medium))
                    .buttonStyle(.glass)
                    .frame(maxWidth: .infinity)
                }
                if let pinned, nodes.contains(where: { $0.id == pinned }) {
                    // Room for the pinned message to reach the top before the reply is long enough
                    Color.clear.frame(height: max(0, height * 0.55))
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(isAtBottom && pinned == nil ? .bottom : .top, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .onScrollGeometryChange(for: Bool.self) { space in
            space.contentOffset.y + space.containerSize.height >= space.contentSize.height + space.contentInsets.bottom - 40
        } action: { _, new in
            // Only a finger lets go of the end; a growing reply does not
            if new { isAtBottom = true } else if isMoving { isAtBottom = false }
        }
        .onScrollGeometryChange(for: Double.self) { $0.containerSize.height - $0.contentInsets.top - $0.contentInsets.bottom } action: { height = $1 }
        .onScrollPhaseChange { _, phase, space in
            isMoving = phase == .interacting || phase == .decelerating
            if phase == .interacting {
                pinned = nil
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
                pinned = sent.id
                withAnimation(.smooth) { position.scrollTo(id: sent.id, anchor: .top) }
            } else if new == old + 1, nodes.last?.message.role == .user {
                isAtBottom = true
                withAnimation(.smooth) { position.scrollTo(edge: .bottom) }
            }
        }
        .task {
            guard let target = app.target, let node = nodes.first(where: { $0.messages.contains { $0.id == target } }) else { return }
            app.target = nil
            isAtBottom = false
            // The list needs to be on screen before it can move
            try? await Task.sleep(for: .milliseconds(120))
            position.scrollTo(id: node.id, anchor: .top)
        }
        .overlay(alignment: engine.settings.display.jumperOnLeft ? .leading : .trailing) {
            if showsJumper, engine.settings.display.showsJumper, nodes.count > 1 {
                jumper(nodes).transition(.move(edge: engine.settings.display.jumperOnLeft ? .leading : .trailing).combined(with: .opacity))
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

    private func jumper(_ nodes: [Node]) -> some View {
        GlassEffectContainer(spacing: 6) {
            VStack(spacing: 6) {
                jump("Scroll to top", "chevron.up.2") { position.scrollTo(edge: .top) }
                jump("Previous message", "chevron.up") { step(-1, nodes) }
                jump("Next message", "chevron.down") { step(1, nodes) }
                jump("Scroll to bottom", "chevron.down.2") { isAtBottom = true; position.scrollTo(edge: .bottom) }
            }
        }
        .padding(8)
    }

    private func jump(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol) {
            pinned = nil
            isAtBottom = false
            withAnimation(.smooth, action)
        }
        .labelStyle(.iconOnly)
        .font(.footnote.weight(.semibold))
        .frame(width: 40, height: 40)
        .contentShape(.circle)
        .buttonStyle(.plain)
        .glassEffect(theme.glass.interactive(), in: .circle)
    }

    private func step(_ by: Int, _ nodes: [Node]) {
        guard let first = nodes.firstIndex(where: { visible.contains($0.id) }) else { return }
        position.scrollTo(id: nodes[min(max(first + by, 0), nodes.count - 1)].id, anchor: .top)
    }
}

/// Shown under a reply while it is being written
private struct WaitingRow: View {
    @Environment(\.theme) private var theme
    let status: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "ellipsis")
                .font(.title2.weight(.bold))
                .foregroundStyle(theme.accent)
                .symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeating)
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary).transition(.opacity) }
        }
        .frame(height: 28)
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
