import Foundation
import Testing
@testable import ZuChatCore

struct CreditWarningTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func atOnceWhenItGetsLow() {
        var warning = CreditWarning()
        warning.read(isLow: false, in: "a")
        #expect(warning.chat == nil)
        warning.read(isLow: true, in: "a")
        #expect(warning.chat == "a")
        warning.close(now: start)
        // Read again after the next reply
        warning.read(isLow: true, in: "a")
        #expect(warning.chat == nil)
        warning.opened("new", isNew: true, after: "a", now: start + 1)
        #expect(warning.chat == "new")
        warning.read(isLow: false, in: "new")
        #expect(warning.chat == nil)
        warning.opened("other", isNew: true, after: "new", now: start + 2)
        #expect(warning.chat == nil)
    }

    @Test func notAgainAndAgain() {
        var warning = CreditWarning()
        warning.read(isLow: true, in: "a")
        warning.opened("b", isNew: false, after: "a", now: start)
        #expect(warning.chat == "b")
        // It was on screen a moment ago
        warning.opened("a", isNew: false, after: "b", now: start + 60)
        #expect(warning.chat == nil)
        warning.opened("c", isNew: false, after: "a", now: start + 70)
        #expect(warning.chat == "c")
        warning.close(now: start + 80)
        warning.opened("d", isNew: false, after: "c", now: start + 90)
        #expect(warning.chat == nil)
        warning.opened("e", isNew: false, after: "d", now: start + 680)
        #expect(warning.chat == "e")
        warning.opened("a", isNew: false, after: "e", now: start + 1900)
        #expect(warning.chat == "a")
    }
}
