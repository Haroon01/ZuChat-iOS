import Foundation
import Testing
@testable import ZuChatCore

/// The five dollar signs of a model: what 10,000 tokens in and 1,000 out cost
struct PriceStepTests {
    private func price(_ input: String, _ output: String) -> Price? { Price(.object(["prompt": .string(input), "completion": .string(output)])) }

    /// At each edge, in US dollars for a token
    @Test(arguments: [
        ("0.0000000001", "0", 1), ("0.000000499", "0", 1), ("0.0000004", "0.000001", 2), ("0.000001999", "0", 2), ("0.000001", "0.00001", 3), ("0.000004999", "0", 3),
        ("0.000004", "0.00001", 4), ("0.000011999", "0", 4), ("0.00001", "0.00002", 5), ("0.0001", "0.0005", 5),
    ])
    func steps(_ input: String, _ output: String, _ step: Int) { #expect(price(input, output)?.step == step) }

    /// What is paid for reading a kept prompt makes no difference
    @Test func withoutTheCache() {
        #expect(Price(.object(["prompt": .string("0.000003"), "completion": .string("0.000015"), "input_cache_read": .string("0")]))?.step == 3)
    }

    @Test func freeAndVarying() {
        #expect(price("0", "0")?.step == 0)
        #expect(price("-1", "-1") == nil)
    }
}
