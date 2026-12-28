import Foundation
import SwiftUI
import ZuChatCore

/// Steps, speed and size of the context under a reply
struct UsageLine: View {
    let message: Message
    let usage: Usage
    let cost: Cost?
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
                if let cost {
                    if let input = cost.input, let output = cost.output {
                        item("arrow.up", input.dollars(isExact: cost.isExact)).accessibilityLabel("Input cost \(input.dollars(isExact: cost.isExact))")
                        item("arrow.down", output.dollars(isExact: cost.isExact)).accessibilityLabel("Output cost \(output.dollars(isExact: cost.isExact))")
                    } else { Text(cost.total.dollars(isExact: cost.isExact)) }
                }
                if let speed { item("bolt", speed) }
                item("square.3.layers.3d", "\(last.total.short) ctx" + (last.cached > 0 ? " (\(last.cached.short) cached)" : ""))
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassPanel(isPresented: $showsDetails) { details }
    }

    private func item(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 3) { Image(systemName: symbol); Text(text) }
    }

    private var details: some View { UsageSheet(last: last, total: usage, steps: steps, speed: speed, seconds: seconds, cost: cost, modelID: message.modelID) }
}

private struct UsageSheet: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let last: Usage
    let total: Usage
    let steps: Int
    let speed: String?
    let seconds: Double?
    let cost: Cost?
    let modelID: ID?

    var body: some View {
        let limit = modelID.flatMap(engine.settings.model).map(\.contextLength).flatMap { $0 > 0 ? $0 : nil }
        VStack(spacing: 0) {
            PanelTitle("Usage")
            PanelList {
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
                VStack(spacing: 14) {
                if steps > 1 {
                    LabeledContent("Steps", value: steps.formatted())
                    LabeledContent("Total input", value: total.prompt.formatted())
                    if total.cached > 0 { LabeledContent("Total cached", value: total.cached.formatted()) }
                    LabeledContent("Total output", value: total.completion.formatted())
                }
                if let cost {
                    if let input = cost.input { LabeledContent("Input cost", value: input.dollars(isExact: cost.isExact)) }
                    if let output = cost.output { LabeledContent("Output cost", value: output.dollars(isExact: cost.isExact)) }
                    LabeledContent("Total cost", value: cost.total.dollars(isExact: cost.isExact))
                }
                if let speed { LabeledContent("Speed", value: speed) }
                if let seconds { LabeledContent("Duration", value: String(format: "%.1fs", seconds)) }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 10)
        }
    }
}

extension Double {
    /// $1.24, $0.031 or $0.00042: small amounts keep two digits that say something
    func dollars(isExact: Bool) -> String {
        let digits = self >= 1 || self <= 0 ? 2 : self >= 0.1 ? 3 : min(7, Int(-log10(self)) + 2)
        return (isExact ? "$" : "~$") + String(format: "%.\(digits)f", self)
    }
}

/// Keeps an eye on the size of the context and on what the chat has cost
struct ContextLabel: View {
    @Environment(Engine.self) private var engine
    let session: Session
    let limit: Int

    var body: some View {
        let tokens = session.chat.estimatedContext(draft: session.draft)
        let ratio = limit > 0 ? Double(tokens) / Double(limit) : 0
        if tokens > 0 {
            VStack(spacing: 1) {
                Text(limit > 0 ? "\(tokens.short) / \(limit.short)" : "\(tokens.short) tokens").foregroundStyle(ratio > 0.8 ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
                if let cost = engine.cost(of: session.chat) { Text(cost.total.dollars(isExact: cost.isExact)).foregroundStyle(.tertiary) }
            }
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Context \(tokens) tokens" + (limit > 0 ? " of \(limit)" : ""))
            .accessibilityIdentifier("context")
        }
    }
}
