import SwiftUI

/// Pulling the chat to the left shows when each message was written, as in Messages
@MainActor @Observable final class TimePeek {
    private(set) var way = 0.0
    static let width = 72.0

    func pull(_ distance: Double) {
        let distance = max(0, distance)
        // Follows the finger until the times are there, and then gives only a little
        let new = distance <= Self.width ? distance : Self.width + (1 - 1 / ((distance - Self.width) / 60 + 1)) * 26
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { way = new }
    }

    func end() { withAnimation(.spring(duration: 0.35, bounce: 0.1)) { way = 0 } }
}

struct Peeking: ViewModifier {
    let peek: TimePeek
    let date: Date

    func body(content: Content) -> some View {
        content
            .offset(x: -peek.way)
            .overlay(alignment: .trailing) {
                if peek.way > 0 {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(date.formatted(date: .omitted, time: .shortened))
                        if !Calendar.current.isDateInToday(date) { Text(date.formatted(.dateTime.day().month(.abbreviated))) }
                    }
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .frame(width: TimePeek.width - 8, alignment: .trailing)
                    .offset(x: TimePeek.width - peek.way)
                    .opacity(min(1, peek.way / TimePeek.width))
                    .allowsHitTesting(false)
                    .transition(.identity)
                }
            }
    }
}
