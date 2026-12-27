import SwiftUI
import ZuChatCore

/// Steps, speed and size of the context under a reply
struct UsageLine: View {
    let message: Message
    let usage: Usage
    @State private var showsDetails = false

    private var last: Usage { message.lastUsage ?? usage }
    private var steps: Int { message.stepCount ?? 1 }
    private var seconds: Double? {
        guard let finished = message.finishedAt else { return nil }
        let seconds = message.generationMillis.map { Double($0) / 1000 } ?? finished.timeIntervalSince(message.createdAt)
        return seconds > 0 ? seconds : nil
    }
    private var speed: String? { seconds.map { String(format: "%.1f tok/s", Double(usage.completion) / $0) } }

    var body: some View {
        Button { showsDetails = true } label: {
            HStack(spacing: 10) {
                if steps > 1 { item("repeat", "\(steps) steps") }
                if let speed { item("bolt", speed) }
                item("square.3.layers.3d", "\(last.total.short) ctx" + (last.cached > 0 ? " (\(last.cached.short) cached)" : ""))
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showsDetails) { details }
    }

    private func item(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 3) { Image(systemName: symbol); Text(text) }
    }

    private var details: some View { UsageSheet(last: last, total: usage, steps: steps, speed: speed, seconds: seconds, modelID: message.modelID) }
}

private struct UsageSheet: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let last: Usage
    let total: Usage
    let steps: Int
    let speed: String?
    let seconds: Double?
    let modelID: ID?

    var body: some View {
        let limit = modelID.flatMap(engine.settings.model).map(\.contextLength).flatMap { $0 > 0 ? $0 : nil }
        NavigationStack {
            List {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledContent("Context") {
                        if let limit {
                            Text("\(last.total.short) / \(limit.short) · \(Int((Double(last.total) / Double(limit) * 100).rounded()))%")
                        } else { Text(last.total.formatted()) }
                    }
                    let parts = [("Cached", last.cached, theme.accent), ("Input", max(0, last.prompt - last.cached), theme.accent.opacity(0.5)), ("Output", last.completion, Color.orange)]
                    GeometryReader { space in
                        let whole = Double(max(limit ?? 0, last.total, 1))
                        HStack(spacing: 2) {
                            ForEach(parts, id: \.0) { part in
                                Capsule().fill(part.2).frame(width: max(8, (space.size.width - 6) * Double(part.1) / whole))
                            }
                            Capsule().fill(.quaternary)
                        }
                    }
                    .frame(height: 10)
                    FlowLayout(spacing: 12) {
                        ForEach(parts, id: \.0) { part in
                            HStack(spacing: 5) {
                                Circle().fill(part.2).frame(width: 8, height: 8)
                                Text("\(part.0) \(part.1.formatted())").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                if steps > 1 {
                    LabeledContent("Steps", value: steps.formatted())
                    LabeledContent("Total input", value: total.prompt.formatted())
                    if total.cached > 0 { LabeledContent("Total cached", value: total.cached.formatted()) }
                    LabeledContent("Total output", value: total.completion.formatted())
                }
                if let speed { LabeledContent("Speed", value: speed) }
                if let seconds { LabeledContent("Duration", value: String(format: "%.1fs", seconds)) }
            }
            .navigationTitle("Usage")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
