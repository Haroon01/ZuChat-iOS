import SwiftUI
import ZuChatCore

/// The pages and the assistant below the list. While the list is scrolled down only the assistant stays, small and in the middle, as
/// Safari does it with its address.
struct DrawerBottom: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let bars: DrawerBars
    @Binding var picks: Bool
    let onPick: () -> Void
    let onAdd: () -> Void
    @Namespace private var glass
    /// A new assistant was asked for in the sheet
    @State private var adds = false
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
                        .touchGlass()
                }
                .buttonStyle(Bare())
                .transition(.opacity)
            }
            // One piece of glass for iOS to draw. Drops that are closer than this run into each other: not at rest, but as soon as they
            // move, so the small bar takes in the round buttons and lets them go again.
            GlassEffectContainer(spacing: Self.gap) {
                HStack(spacing: Self.gap) {
                    if !isSmall, !bars.isGathered {
                        page("Statistics", "chart.bar", .statistics)
                        page("Settings", "gearshape", .settings)
                    }
                    who(assistant, isSmall)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, isSmall ? 18 : 24)
        .frame(maxWidth: .infinity)
    }

    private static let gap = 12.0

    private func who(_ assistant: Assistant, _ isSmall: Bool) -> some View {
        Button {
            if isSmall { return bars.grow() }
            onPick()
            bars.gather(true)
            picks = true
        } label: {
            HStack(spacing: isSmall ? 7 : 10) {
                AvatarView(name: assistant.title, avatar: assistant.avatar, size: 36)
                    .scaleEffect(isSmall ? 0.62 : 1)
                    .frame(width: isSmall ? 22 : 36, height: isSmall ? 22 : 36)
                Text(assistant.title).font(isSmall ? .footnote.weight(.medium) : .body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                if !isSmall { Spacer(minLength: 0) }
            }
            .padding(.leading, 9)
            .padding(.trailing, 14)
            .frame(maxWidth: isSmall ? 200 : .infinity)
            .fixedSize(horizontal: isSmall, vertical: false)
            .frame(height: isSmall ? 36 : 54)
            .contentShape(.capsule)
            .touchGlass()
            .glassEffectID("assistant", in: glass)
        }
        .buttonStyle(Bare())
        .accessibilityHint(isSmall ? "Shows all buttons" : "Changes the assistant")
        .accessibilityIdentifier("assistant")
        .growingPanel(isPresented: $picks) {
            // The buttons part again as the sheet goes back into the bar
            bars.gather(false)
        } onClosed: {
            bars.gather(false)
            if adds {
                adds = false
                onAdd()
            }
        } content: {
            AssistantPanel(selected: assistant.id) { id in
                picks = false
                if id != assistant.id { app.select(assistant: id) }
            } onEdit: { id in
                picks = false
                app.path.append(.assistant(id))
            } onAdd: {
                adds = true
                picks = false
            }
        }
    }

    private func page(_ title: String, _ symbol: String, _ route: Route) -> some View {
        Button { app.path.append(route) } label: {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 54, height: 54).contentShape(.circle).touchGlass().glassEffectID(title, in: glass)
        }
        .buttonStyle(Bare())
        .accessibilityLabel(title)
    }
}
