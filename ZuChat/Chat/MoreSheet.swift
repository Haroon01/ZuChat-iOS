import SwiftUI
import ZuChatCore

/// What the "+" button offers
struct MoreSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let session: Session
    let onAttach: (AttachmentSource) -> Void
    @State private var compresses = false

    var body: some View {
        let settings = engine.settings
        let model = settings.model(of: session.chat), provider = model.flatMap(settings.provider)
        NavigationStack {
            List {
                Section {
                    FlowLayout(spacing: 10) {
                        tile("Take Picture", "camera", .camera)
                        tile("Photo", "photo.on.rectangle", .photos)
                        if provider?.kind == .google || provider?.host == "openrouter.ai" {
                            tile("Video", "film", .videos)
                            tile("Audio", "waveform", .audio)
                        }
                        tile("Upload File", "folder", .files)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    if let model, provider?.supportsBuiltInSearch == true {
                        Picker(selection: Binding { model.tools.contains(.search) } set: { engine.setSearch($0, in: session) }) {
                            Text("Off").tag(false)
                            Text("Model Search").tag(true)
                        } label: { RowLabel("Web Search", "Use the model's own search", symbol: "globe") }
                    }
                    if settings.assistant(session.chat.assistantID).contextLimit <= 0 {
                        Button { compresses = true } label: { compressRow(model) }.buttonStyle(.plain).disabled(session.isRunning || session.chat.nodes.isEmpty)
                    }
                }
                .listRowBackground(theme.card)
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 26, for: .scrollContent)
            .navigationDestination(isPresented: $compresses) {
                CompressPage { extra, keep in
                    dismiss()
                    engine.compress(session, extra: extra, keep: keep)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func tile(_ title: String, _ symbol: String, _ source: AttachmentSource) -> some View {
        Button { onAttach(source) } label: {
            VStack(spacing: 8) {
                IconCircle(symbol: symbol, size: 44)
                Text(title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 104, height: 96)
            .background(theme.card, in: .rect(cornerRadius: 24))
        }
        .buttonStyle(.plain)
    }

    private func compressRow(_ model: Model?) -> some View {
        let tokens = session.chat.contextTokens, limit = model?.contextLength ?? 0
        var detail = "\(session.chat.nodes.count) messages"
        if let tokens { detail += limit > 0 ? " · \(tokens.short) / \(limit.short) tokens" : " · \(tokens.short) tokens" }
        return HStack {
            RowLabel("Compress History", detail, symbol: "rectangle.compress.vertical")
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    let onConfirm: (String, Int) -> Void
    @State private var extra = ""
    @State private var keep = 0

    var body: some View {
        Form {
            Group {
                Section {
                    FieldRow(title: "Additional Instructions (Optional)", prompt: "Specify what to preserve or focus on", axis: .vertical, text: $extra)
                } header: {
                    Text("Compress the conversation into a summary to save tokens").textCase(nil)
                }
                Section {
                    Stepper("Keep recent messages: \(keep)", value: $keep, in: 0...100)
                } footer: {
                    Text("These messages are not compressed and stay after the summary. 0 compresses everything and reuses the prompt cache best; if the conversation is too long to compress, keep more messages.")
                }
            }
            .listRowBackground(theme.card)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Compress Conversation History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Confirm", systemImage: "checkmark") { onConfirm(extra, keep) } } }
    }
}
