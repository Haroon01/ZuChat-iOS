import Foundation

/// In which chat the warning about low credit shows. Nothing of this is kept when the app ends.
public struct CreditWarning: Sendable, Equatable {
    /// An existing chat stays without it for so long after it was closed in any chat, and after that chat was last on screen
    static let afterClosing = 600.0, afterReading = 1800.0

    public private(set) var chat: ID?
    private var isLow = false
    private var closed: Date?
    private var left: [ID: Date] = [:]

    public init() {}

    /// The balance was read while this chat was on screen
    public mutating func read(isLow: Bool, in id: ID) {
        if !isLow { (chat, closed) = (nil, nil) } else if !self.isLow { chat = id }
        self.isLow = isLow
    }

    /// Another chat came on screen
    public mutating func opened(_ id: ID, isNew: Bool, after old: ID, now: Date = .now) {
        left[old] = now
        func isOver(_ date: Date?, _ wait: Double) -> Bool { date.map { now.timeIntervalSince($0) >= wait } ?? true }
        chat = isLow && (isNew || isOver(closed, Self.afterClosing) && isOver(left[id], Self.afterReading)) ? id : nil
    }

    public mutating func close(now: Date = .now) { (chat, closed) = (nil, now) }
}
