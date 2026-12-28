import SwiftUI

/// Pulling the chat to the left shows when each message was written, as in Messages
@MainActor @Observable final class TimePeek {
    private(set) var way = 0.0
    static let width = 72.0
    private static let limit = 130.0

    func pull(_ distance: Double) {
        // Heavier than the finger from the start, and more so the further it goes
        let new = Self.limit * (1 - 1 / (max(0, distance) * 0.75 / Self.limit + 1))
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { way = new }
    }

    func end() { withAnimation(.spring(duration: 0.45, bounce: 0)) { way = 0 } }
}

struct Peeking: ViewModifier {
    let peek: TimePeek
    let date: Date

    func body(content: Content) -> some View { content.modifier(Pulled(way: peek.way, date: date)) }

    /// Knows where the message is during the way back too, so that the time leaves with it
    private struct Pulled: ViewModifier, Animatable {
        var way: Double
        let date: Date
        var animatableData: Double { get { way } set { way = newValue } }

        func body(content: Content) -> some View {
            content
                .offset(x: -way)
                .overlay(alignment: .trailing) {
                    if way > 0.3 { label.offset(x: TimePeek.width - way).opacity(min(1, way / 45)).transition(.identity) }
                }
        }

        private var label: some View {
            VStack(alignment: .trailing, spacing: 1) {
                Text(date.formatted(date: .omitted, time: .shortened))
                if !Calendar.current.isDateInToday(date) { Text(date.formatted(.dateTime.day().month(.abbreviated))) }
            }
            .font(.caption2.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize()
            .frame(width: TimePeek.width - 8, alignment: .trailing)
            .allowsHitTesting(false)
        }
    }
}
