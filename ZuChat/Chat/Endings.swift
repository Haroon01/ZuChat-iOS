import SwiftUI
import ZuChatCore

/// Below a reply that ended at the length limit of the model
struct CutOff: View {
    @Environment(Engine.self) private var engine
    let session: Session
    let canGoOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            Label("Reply cut off", systemImage: "scissors").font(.footnote).foregroundStyle(.secondary)
            if canGoOn { Button("Continue") { engine.goOn(session) }.modifier(SmallButton()) }
        }
        .accessibilityElement(children: .contain)
    }
}

/// In place of a reply that failed
struct FailedReply: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let failure: Failure
    let session: Session
    @State private var isOpen = false
    @State private var picksModel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Label(failure.title, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.semibold)).labelStyle(Warning())
                    Text(failure.message).font(.footnote).foregroundStyle(.secondary).lineLimit(isOpen ? nil : 3)
                }
                .multilineTextAlignment(.leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the whole message")
            HStack(spacing: 8) {
                Button("Retry", systemImage: "arrow.clockwise") { engine.retry(failure, in: session) }.modifier(SmallButton())
                if failure.isOffline { Button("Choose Model") { picksModel = true }.modifier(SmallButton()) }
            }
        }
        .padding(.horizontal, Bubble.side)
        .padding(.vertical, Bubble.top + 2)
        .background(theme.reply, in: .rect(cornerRadius: Bubble.corner))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Bubble.corner))
        .contextMenu {
            Button("Copy error message", systemImage: "doc.on.doc") { UIPasteboard.general.string = "\(failure.title)\n\(failure.message)" }
            Button("Dismiss error", systemImage: "xmark") { withAnimation { engine.dismiss(failure) } }
        }
        .padding(.trailing, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .listPanel(isPresented: $picksModel) { ModelPicker(selected: engine.model(of: session.chat)?.id, thinking: nil) { engine.setModel($0.id, in: session) } }
    }

    private struct Warning: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 6) {
                configuration.icon.foregroundStyle(.red)
                configuration.title
            }
        }
    }
}

private struct SmallButton: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.footnote.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule)
    }
}
