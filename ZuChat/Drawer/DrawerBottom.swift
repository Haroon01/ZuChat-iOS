import SwiftUI
import ZuChatCore

/// The assistant and the pages below the list. While the list is scrolled down only the assistant stays, small and in the middle, as
/// Safari does it with its address.
struct DrawerBottom: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let bars: DrawerBars
    @Binding var picks: Bool
    let onPick: () -> Void
    let onAdd: () -> Void
    @Namespace private var glass
    /// With the room below it
    static let height = 78.0

    var body: some View {
        let assistant = engine.settings.assistant, isSmall = bars.isSmall
        VStack(spacing: 8) {
            if !isSmall, assistant.memory, engine.memory.status[assistant.memoryID]?.isRunning == true {
                Button { app.path.append(.memory(assistant.id)) } label: {
                    HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Dreaming…").font(.footnote.weight(.medium)) }
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .contentShape(.capsule)
                }
                .buttonStyle(Swelling(glass: theme.glass, id: "memory", space: glass))
                .transition(.opacity)
            }
            // One piece of glass for iOS to draw, whose drops run into each other
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 12) {
                    who(assistant, isSmall)
                    if !isSmall {
                        page("Statistics", "chart.bar", .statistics)
                        page("Settings", "gearshape", .settings)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, isSmall ? 18 : 24)
        .frame(maxWidth: .infinity)
    }

    private func who(_ assistant: Assistant, _ isSmall: Bool) -> some View {
        Button {
            if isSmall { return bars.grow() }
            onPick()
            picks = true
        } label: {
            HStack(spacing: isSmall ? 7 : 12) {
                AvatarView(name: assistant.title, avatar: assistant.avatar, size: 36)
                    .scaleEffect(isSmall ? 0.62 : 1)
                    .frame(width: isSmall ? 22 : 36, height: isSmall ? 22 : 36)
                Text(assistant.title).font(isSmall ? .footnote.weight(.medium) : .body.weight(.medium)).lineLimit(1)
                if !isSmall { Spacer(minLength: 0) }
            }
            .padding(.leading, isSmall ? 9 : 9)
            .padding(.trailing, 14)
            .frame(maxWidth: isSmall ? 200 : .infinity)
            .fixedSize(horizontal: isSmall, vertical: false)
            .frame(height: isSmall ? 36 : 54)
            .contentShape(.capsule)
        }
        .buttonStyle(Swelling(glass: theme.glass, id: "assistant", space: glass))
        .accessibilityHint(isSmall ? "Shows all buttons" : "Changes the assistant")
        .accessibilityIdentifier("assistant")
        .glassPanel(isPresented: $picks) {
            AssistantPanel(selected: assistant.id) { id in
                picks = false
                if id != assistant.id { app.select(assistant: id) }
            } onEdit: { id in
                picks = false
                app.path.append(.assistant(id))
            } onAdd: {
                picks = false
                Task {
                    // Once the panel is gone
                    try? await Task.sleep(for: .seconds(0.4))
                    onAdd()
                }
            }
        }
    }

    private func page(_ title: String, _ symbol: String, _ route: Route) -> some View {
        Button { app.path.append(route) } label: {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 54, height: 54).contentShape(.circle)
        }
        .buttonStyle(Swelling(glass: theme.glass, id: title, space: glass))
        .accessibilityLabel(title)
    }
}

/// Glass that swells under a finger, as that of iOS does. The interactive glass of iOS is also pulled along by the finger, and after a
/// quick swipe over it iOS leaves it that way, in the wrong place and shape or not to be seen at all.
private struct Swelling: ButtonStyle {
    let glass: Glass
    let id: String
    let space: Namespace.ID

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.08 : 0)
            .glassEffect(glass, in: .capsule)
            .glassEffectID(id, in: space)
            .scaleEffect(configuration.isPressed ? 1.07 : 1)
            .animation(.spring(duration: 0.34, bounce: 0.5), value: configuration.isPressed)
    }
}
