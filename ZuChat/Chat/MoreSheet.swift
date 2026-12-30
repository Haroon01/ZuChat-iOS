import SwiftUI
import ZuChatCore

/// What the "+" button offers
struct MoreSheet: View {
    @Environment(\.closePanel) private var close
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let session: Session
    let onAttach: (AttachmentSource) -> Void
    @State private var compresses = false

    var body: some View {
        let use = engine.context(of: session)
        VStack(spacing: 0) {
            if compresses {
                CompressPage { extra, keep in
                    close()
                    engine.compress(session, extra: extra, keep: keep)
                }
                .transition(.opacity)
            } else {
                PanelList {
                    FlowLayout(spacing: 10) {
                        tile("Take Picture", "camera", .camera)
                        tile("Photo", "photo", .photos)
                        tile("Video", "video", .videos)
                        tile("Audio", "waveform", .audio)
                        tile("Upload File", "doc", .files)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 10)
                    // With a smaller window, every message would need a new summary
                    if use.window.isMax {
                        PanelRow { withAnimation(.snappy) { compresses = true } } label: { compressRow(use) }
                            .disabled(session.isRunning || session.chat.nodes.isEmpty)
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private func tile(_ title: String, _ symbol: String, _ source: AttachmentSource) -> some View {
        Button { onAttach(source) } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.title2).frame(height: 32).accessibilityHidden(true)
                Text(title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 104, height: 96)
            // Glass on the glass of the panel would show nothing
            .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 24))
            .contentShape(.rect(cornerRadius: 24))
        }
        .buttonStyle(Sinking())
    }

    private func compressRow(_ use: ContextUse) -> some View {
        let tokens = use.tokens, limit = use.window.limit
        var detail = "\(session.chat.nodes.count) messages"
        if tokens > 0 { detail += limit > 0 ? " · \(tokens.short) / \(limit.short) tokens" : " · \(tokens.short) tokens" }
        return HStack {
            RowLabel("Compress History", detail, symbol: "arrow.down.right.and.arrow.up.left", isPlain: true)
            Spacer()
            if tokens > 0, limit > 0 {
                Gauge(value: min(Double(tokens) / Double(limit), 1)) { EmptyView() }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .scaleEffect(0.5)
                    .frame(width: 32, height: 32)
            }
        }
        .contentShape(.rect)
    }
}

private struct CompressPage: View {
    let onConfirm: (String, Int) -> Void
    @State private var extra = ""
    @State private var keep = 0

    var body: some View {
        VStack(spacing: 14) {
            Text("Compress History").font(.headline)
            Text("Turns the chat into a summary, which saves tokens").font(.footnote).foregroundStyle(.secondary)
            TextField("Additional instructions: what to preserve or focus on (optional)", text: $extra, axis: .vertical)
                .lineLimit(2...5)
                .padding(14)
                .background(.quaternary, in: .rect(cornerRadius: Corner.block))
            Stepper("Keep recent messages: \(keep)", value: $keep, in: 0...100)
            Text("These messages are not compressed and stay after the summary. 0 compresses everything and reuses the prompt cache best; if the conversation is too long to compress, keep more messages.")
                .font(.footnote).foregroundStyle(.secondary)
            Button { onConfirm(extra, keep) } label: { Text("Compress").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }
}
