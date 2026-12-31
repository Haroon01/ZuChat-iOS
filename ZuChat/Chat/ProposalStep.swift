import SwiftUI
import ZuChatCore

/// A change to a list of the user, which the assistant offers and the user approves or dismisses
struct ProposalStep: View {
    @Environment(\.chatScroll) private var scroll
    let tool: ToolCall
    let isCard: Bool
    let onDecide: (Approval) -> Void

    var body: some View {
        let proposal = Proposal(tool.arguments)
        if tool.isPending, let proposal {
            VStack(alignment: .leading, spacing: 12) {
                Text(proposal.question.nonBlank ?? "Change your list?").font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                change(proposal)
                HStack(spacing: 10) {
                    Button("Dismiss") { decide(.denied("")) }.buttonStyle(.bordered)
                    Button("Approve") { decide(.approved) }.buttonStyle(.borderedProminent)
                }
                .buttonBorderShape(.capsule)
                .font(.subheadline.weight(.medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
        } else {
            let outcome = Proposal.outcome(of: tool)
            StepRow(symbol: Self.symbol(outcome), isRunning: outcome == nil, title: Self.title(proposal, outcome), isCard: isCard)
        }
    }

    private func decide(_ approval: Approval) {
        scroll?.stay()
        // Once the list knows
        Task { withAnimation(.snappy) { onDecide(approval) } }
    }

    private func change(_ proposal: Proposal) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            switch proposal.action {
            case .add:
                line(proposal.newLine, symbol: "plus")
                Text("Below “\(proposal.below)”").font(.footnote).foregroundStyle(.secondary)
            case .move:
                line(proposal.line, symbol: "arrow.turn.down.right")
                Text("Moves below “\(proposal.below)”").font(.footnote).foregroundStyle(.secondary)
            case .remove: line(proposal.line, symbol: "minus", isGone: true)
            case .change:
                line(proposal.line, symbol: "minus", isGone: true)
                line(proposal.newLine, symbol: "plus")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.background.opacity(0.6), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private func line(_ text: String, symbol: String, isGone: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(width: 16).accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.medium)).strikethrough(isGone).foregroundStyle(isGone ? .secondary : .primary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityLabel(isGone ? "Removes \(text)" : text)
    }

    static func title(_ proposal: Proposal?, _ outcome: Proposal.Outcome?) -> String {
        guard let proposal, let outcome else { return "Looking at your list" }
        switch (outcome, proposal.action) {
        case (.made, .add): return "Added “\(proposal.newLine)”"
        case (.made, .move): return "Moved “\(proposal.line)”"
        case (.made, .remove): return "Removed “\(proposal.line)”"
        case (.made, .change): return "Changed “\(proposal.line)”"
        case (.dismissed, _): return "Dismissed: \(proposal.question)"
        case (.passed, _): return "Not answered: \(proposal.question)"
        case (.failed, _): return "Your list was not changed"
        }
    }

    private static func symbol(_ outcome: Proposal.Outcome?) -> String {
        switch outcome {
        case .made: "checkmark.circle"
        case .dismissed, .passed: "xmark.circle"
        case .failed: "exclamationmark.circle"
        case nil: "checklist"
        }
    }
}
