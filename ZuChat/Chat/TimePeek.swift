import SwiftUI

/// Pulling the chat to the left shows when each message was written, as in Messages
@MainActor @Observable final class TimePeek {
    private(set) var way = 0.0
    /// The part of the screen between the header and the message box
    @ObservationIgnored var visible: ClosedRange<Double> = 0...800
    /// A pull of about 90 points brings the times into view as a whole
    static let width = 50.0
    private static let limit = 130.0

    func pull(_ distance: Double) {
        Smooth.begins(.times)
        // Heavier than the finger from the start, and more so the further it goes
        let new = Self.limit * (1 - 1 / (max(0, distance) * 0.9 / Self.limit + 1))
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { way = new }
    }

    func end() {
        Smooth.runs(.times, for: 0.6)
        withAnimation(.spring(duration: 0.45, bounce: 0)) { way = 0 }
    }
}

struct Peeking: ViewModifier {
    let peek: TimePeek
    let date: Date

    func body(content: Content) -> some View { content.modifier(Pulled(way: peek.way, date: date, visible: peek.visible)) }

    /// Knows where the message is during the way back too, so that the time leaves with it
    private struct Pulled: ViewModifier, Animatable {
        var way: Double
        let date: Date
        let visible: ClosedRange<Double>
        var animatableData: Double { get { way } set { way = newValue } }

        func body(content: Content) -> some View {
            content
                .offset(x: -way)
                .overlay(alignment: .trailing) {
                    if way > 0.3 {
                        let visible = visible
                        label
                            .frame(maxHeight: .infinity)
                            // In the middle of what can be seen of the message, which may be longer than the screen
                            .visualEffect { label, space in
                                let frame = space.frame(in: .global)
                                let top = max(frame.minY, visible.lowerBound), bottom = min(frame.maxY, visible.upperBound)
                                let limit = max(0, frame.height / 2 - 16)
                                return label.offset(y: bottom > top ? min(max((top + bottom) / 2 - frame.midY, -limit), limit) : 0)
                            }
                            .offset(x: TimePeek.width - way)
                            .opacity(min(1, way / 32))
                            .transition(.identity)
                    }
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
            .frame(width: TimePeek.width - 6, alignment: .trailing)
            .allowsHitTesting(false)
        }
    }
}
