import SwiftUI
import ZuChatCore

struct ChatPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let session: Session
    @State private var asksTitle = false
    @State private var title = ""
    @State private var asksDelete = false
    @State private var top = 110.0
    @State private var motion = BoxMotion()
    @Namespace private var glass

    var body: some View {
        let assistant = engine.settings.assistant(session.chat.assistantID)
        MessageList(session: session, assistant: assistant, motion: motion)
            .background {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    if top != frame.minY { top = frame.minY }
                    if frame.height > 0 { app.peek.visible = frame.minY...frame.maxY }
                }
            }
            .background { ChatBackground(assistant: assistant).ignoresSafeArea() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // The arrow comes out of the box as a drop, and runs back into it
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 8) {
                        FailureCards(chatID: session.id)
                        Composer(session: session, motion: motion, top: top).glassEffectID("box", in: glass)
                    }
                    .overlay(alignment: .top) { EndArrow(motion: motion, glass: glass).alignmentGuide(.top) { $0[.bottom] + 10 } }
                }
                .modifier(Lifted(motion: motion))
                .modifier(Reserved(motion: motion))
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { bar(assistant) }
            .textPrompt("Edit title", isPresented: $asksTitle, text: $title) { engine.rename(session.id, $0.trimmed) }
            .confirmation("Confirm Delete", isPresented: $asksDelete, message: "Delete this conversation? This cannot be undone.") {
                app.deleteChat(session.id)
            }
            .autocorrectionDisabled(engine.settings.usesPrivateKeyboard(for: assistant.id))
    }

    @ToolbarContentBuilder private func bar(_ assistant: Assistant) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Conversation list", systemImage: "sidebar.leading") { app.isDrawerOpen = true }
        }
        ToolbarItem(placement: .principal) { titleButton(assistant) }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("New conversation", systemImage: "square.and.pencil") { app.newChat() }
            Menu("More options", systemImage: "ellipsis") {
                Button("Rename", systemImage: "pencil", action: rename)
                Button("Delete", systemImage: "trash", role: .destructive) { asksDelete = true }
            }
            .disabled(session.chat.nodes.isEmpty)
        }
    }

    private func titleButton(_ assistant: Assistant) -> some View {
        Button(action: rename) {
            VStack(alignment: .leading, spacing: 0) {
                Text(session.chat.title.nonBlank ?? "New Chat").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                if let model = engine.settings.model(of: session.chat), let provider = engine.settings.provider(of: model) {
                    Text("\(assistant.title) / \(model.title) (\(provider.name))").font(.caption2).foregroundStyle(.secondary)
                    if engine.settings.display.showsContext { ContextLabel(session: session, limit: model.contextLength) }
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edits the title")
    }

    private func rename() {
        guard !session.chat.nodes.isEmpty else { return app.say("Please chat first before editing the title") }
        title = session.chat.title
        asksTitle = true
    }
}

struct ChatBackground: View {
    @Environment(\.theme) private var theme
    let assistant: Assistant

    var body: some View {
        theme.background
            .overlay { if assistant.gradient { MovingGradient().opacity(theme.isDark ? 0.35 : 0.45) } }
            .overlay {
                if let picture = assistant.background?.nonBlank {
                    // The picture must not decide the size of the page
                    Color.clear.overlay { RemotePicture(url: picture) { Color.clear } }.clipped().opacity(assistant.backgroundOpacity)
                }
            }
    }
}

private struct MovingGradient: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: isStill)) { time in
            let t = time.date.timeIntervalSinceReferenceDate / 5
            let x = Float(0.5 + 0.22 * sin(t)), y = Float(0.5 + 0.22 * cos(t * 0.8))
            let tones = [Color.pink, .blue, .yellow, .green]
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0], [0, 0.5], [x, y], [1, 0.5], [0, 1], [0.5, 1], [1, 1],
            ], colors: [tones[0], tones[1], tones[2], tones[3], theme.background, tones[0], tones[1], tones[2], tones[3]])
        }
    }
}
