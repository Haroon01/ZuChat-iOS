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
        let settings = engine.settings
        let model = settings.model(of: session.chat), provider = model.flatMap(settings.provider)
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
                        if provider?.kind == .google || provider?.host == "openrouter.ai" {
                            tile("Video", "video", .videos)
                            tile("Audio", "waveform", .audio)
                        }
                        tile("Upload File", "doc", .files)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 10)
                    if let model, provider?.supportsBuiltInSearch == true {
                        Toggle(isOn: Binding { model.tools.contains(.search) } set: { engine.setSearch($0, in: session) }) {
                            RowLabel("Web Search", "Use the model's own search", symbol: "globe", isPlain: true)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 50)
                    }
                    if settings.assistant(session.chat.assistantID).contextLimit <= 0 {
                        PanelRow { withAnimation(.snappy) { compresses = true } } label: { compressRow(model) }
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

    private func compressRow(_ model: Model?) -> some View {
        let tokens = session.chat.contextTokens, limit = model?.contextLength ?? 0
        var detail = "\(session.chat.nodes.count) messages"
        if let tokens { detail += limit > 0 ? " · \(tokens.short) / \(limit.short) tokens" : " · \(tokens.short) tokens" }
        return HStack {
            RowLabel("Compress History", detail, symbol: "arrow.down.right.and.arrow.up.left", isPlain: true)
            Spacer()
            if let tokens, limit > 0 {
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
    @Environment(\.theme) private var theme
    let onConfirm: (String, Int) -> Void
    @State private var extra = ""
    @State private var keep = 0

    var body: some View {
        VStack(spacing: 14) {
            Text("Compress Conversation History").font(.headline)
            Text("Compress the conversation into a summary to save tokens").font(.footnote).foregroundStyle(.secondary)
            TextField("Additional instructions: what to preserve or focus on (optional)", text: $extra, axis: .vertical)
                .lineLimit(2...5)
                .padding(14)
                .background(.quaternary, in: .rect(cornerRadius: Corner.block))
            Stepper("Keep recent messages: \(keep)", value: $keep, in: 0...100)
            Text("These messages are not compressed and stay after the summary. 0 compresses everything and reuses the prompt cache best; if the conversation is too long to compress, keep more messages.")
                .font(.footnote).foregroundStyle(.secondary)
            Button { onConfirm(extra, keep) } label: { Text("Confirm").foregroundStyle(theme.onAccent).frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
    }
}
