import Foundation

/// The two date formats in saved data: moments ("2026-01-05T10:30:00.5Z") and local times without a zone
public enum DateText {
    public static func parse(_ text: String?) -> Date? {
        guard var text, text.count >= 10 else { return nil }
        let isUTC = text.hasSuffix("Z")
        if isUTC { text.removeLast() }
        let halves = text.split(separator: "T", maxSplits: 1)
        let day = halves[0].split(separator: "-").compactMap { Int($0) }
        guard day.count == 3 else { return nil }
        var c = DateComponents(year: day[0], month: day[1], day: day[2])
        var fraction = 0.0
        if halves.count == 2 {
            let time = halves[1].split(separator: ":")
            c.hour = time.first.flatMap { Int($0) }
            c.minute = time.count > 1 ? Int(time[1]) : 0
            if time.count > 2, let seconds = Double(time[2]) {
                c.second = Int(seconds)
                fraction = seconds - seconds.rounded(.down)
            }
        }
        return calendar(utc: isUTC).date(from: c)?.addingTimeInterval(fraction)
    }

    public static func moment(_ date: Date) -> String { format(date, utc: true) + "Z" }
    public static func local(_ date: Date) -> String { format(date, utc: false) }

    private static func calendar(utc: Bool) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc ? TimeZone(secondsFromGMT: 0)! : .current
        return calendar
    }

    private static func format(_ date: Date, utc: Bool) -> String {
        let millis = date.millis
        let seconds = (Double(millis) / 1000).rounded(.down)
        let c = calendar(utc: utc)
            .dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: seconds))
        func pad(_ value: Int?, _ width: Int) -> String {
            let text = String(value ?? 0)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        let day = "\(pad(c.year, 4))-\(pad(c.month, 2))-\(pad(c.day, 2))"
        let time = "\(pad(c.hour, 2)):\(pad(c.minute, 2)):\(pad(c.second, 2))"
        return "\(day)T\(time).\(pad(millis - Int(seconds) * 1000, 3))"
    }
}

extension Date {
    public init(millis: Int) { self.init(timeIntervalSince1970: Double(millis) / 1000) }
    public var millis: Int { Int((timeIntervalSince1970 * 1000).rounded()) }
}

/// Ids are lower-case UUIDs, as Android writes them
public typealias ID = String
public func newID() -> ID { UUID().uuidString.lowercased() }

extension StringProtocol {
    public var isBlank: Bool { allSatisfy(\.isWhitespace) }
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension String {
    /// nil when blank
    public var nonBlank: String? { isBlank ? nil : self }
}

extension Character {
    /// Shown as a picture, however many parts it has. Digits and signs such as © only count in their colourful form.
    public var isEmoji: Bool {
        guard let first = unicodeScalars.first, first.properties.isEmoji else { return false }
        // Half a flag is a letter
        if (0x1F1E6...0x1F1FF).contains(first.value) { return unicodeScalars.count == 2 }
        return first.properties.isEmojiPresentation || unicodeScalars.dropFirst().contains { $0.value == 0xFE0F || $0.properties.isEmojiModifier }
    }
}
