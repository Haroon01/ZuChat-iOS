import SwiftUI
import ZuChatCore

/// The pages and the assistant below the list
struct DrawerBottom: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let onPick: () -> Void
    /// With the room below it
    static let height = 78.0

    var body: some View {
        let assistant = engine.settings.assistant
        VStack(spacing: 8) {
            if assistant.memory, engine.memory.status[assistant.memoryID]?.isRunning == true {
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
            // One piece of glass for iOS to draw
            GlassEffectContainer(spacing: Self.gap) {
                HStack(spacing: Self.gap) {
                    page("Statistics", "chart.bar", .statistics)
                    page("Settings", "gearshape", .settings)
                    who(assistant)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }

    private static let gap = 12.0

    private func who(_ assistant: Assistant) -> some View {
        Button(action: onPick) {
            HStack(spacing: 10) {
                AvatarView(name: assistant.title, avatar: assistant.avatar, size: 36)
                Text(assistant.title).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .padding(.leading, 9)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .contentShape(.capsule)
            .touchGlass()
        }
        .buttonStyle(Bare())
        .accessibilityHint("Changes the assistant")
        .accessibilityIdentifier("assistant")
    }

    private func page(_ title: String, _ symbol: String, _ route: Route) -> some View {
        Button { app.path.append(route) } label: {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 54, height: 54).contentShape(.circle).touchGlass()
        }
        .buttonStyle(Bare())
        .accessibilityLabel(title)
    }
}
