import SwiftUI
import ZuChatCore

struct ChatPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let session: Session
    @State private var motion = BoxMotion()

    var body: some View {
        let assistant = engine.settings.assistant(session.chat.assistantID)
        ChatStage(session: session, motion: motion)
            .ignoresSafeArea()
            .background {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    if frame.height > 0 { app.peek.visible = frame.minY...(frame.maxY - 106) }
                }
            }
            .background { ChatBackground(assistant: assistant).ignoresSafeArea() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { bar(assistant) }
            // Text that was being selected is an ordinary message again, whichever way the chat is left
            .background { Leaving { motion.stage?.scroll.endSelection() } }
    }

    @ToolbarContentBuilder private func bar(_ assistant: Assistant) -> some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Conversation list", systemImage: "sidebar.leading") { app.isDrawerOpen = true }
        }
        ToolbarItem(placement: .principal) { who(assistant) }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                if session.isTemporary { withAnimation { engine.keep(session) } } else { app.newTemporaryChat() }
            } label: {
                Label {
                    Text(session.isTemporary ? "Save Chat" : "Temporary Chat")
                } icon: {
                    Image(session.isTemporary ? "ghost.slash" : "ghost").contentTransition(.symbolEffect(.replace))
                }
            }
            Button("New conversation", systemImage: "square.and.pencil") { app.newChat() }
        }
    }

    private func who(_ assistant: Assistant) -> some View {
        Button { app.path.append(.assistant(assistant.id)) } label: {
            HStack(spacing: 9) {
                AssistantPicture(assistant: assistant, size: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text(assistant.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    if engine.settings.display.showsContext { ContextLabel(session: session) }
                }
            }
            .lineLimit(1)
            .padding(.leading, 5)
            .padding(.trailing, 16)
            .frame(height: 44)
            .contentShape(.capsule)
            .touchGlass()
        }
        .buttonStyle(Bare())
        // As wide as what is in it, and at most up to the buttons on the right
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHint("Opens the settings of the assistant")
    }
}

/// Says when the list or a page comes over the chat, or the chat goes. Apart, so that the page is not drawn again for it.
private struct Leaving: View {
    @Environment(AppModel.self) private var app
    let action: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: app.isDrawerOpen || !app.path.isEmpty) { action() }
            .onDisappear { action() }
    }
}

/// The message box, and what lies on it
struct ChatBox: View {
    let session: Session
    let motion: BoxMotion
    @Namespace private var glass

    var body: some View {
        // One piece of glass for iOS to draw. The arrow stays far enough from the box not to run into it.
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 8) {
                FailureCards(chatID: session.id)
                CreditNotice(chatID: session.id)
                OfflineNotice()
                Composer(session: session, motion: motion).glassEffectID("box", in: glass)
            }
            .onGeometryChange(for: Double.self) { $0.size.height } action: { motion.stage?.sized($0) }
            .overlay(alignment: .top) { EndArrow(motion: motion, glass: glass).alignmentGuide(.top) { $0[.bottom] + 14 } }
        }
        .padding(.bottom, motion.floor + 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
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
