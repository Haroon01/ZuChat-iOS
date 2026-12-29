import Testing
@testable import ZuChatCore

/// Text that grows only changes at its end: what stands above is being read
@Suite struct GrowingTests {
    static let reply = """
    # How bread rises

    Bread rises because *yeast* makes gas. There are **three** things to know, each with its own rules:

    1. **Yeast** eats sugar and makes gas.
    2. **Gluten** holds that gas.
    3. **Heat** sets the shape.

    ## What to do

    - Mix the flour and water
      - Use warm water
      - Not hot water
    - Knead it for ten minutes

    - Let it rest

    1. First, warm the bowl.

       It should feel like your hand.

    2. Then add the flour.

    | Flour | Water |
    |:------|------:|
    | 500 g | 325 g |
    | 1 kg | 650 g |

    > A quote with **bold** words
    > over two lines

    ```swift
    let water = flour * 0.65
    print(water)
    ```

    The share is $w = 0.65$ of the flour, see [this page](https://example.com/bread) for `more`.

    ---

    ### In short

    Take your time - it is worth it.
    """

    private func lines(_ blocks: [Block], _ depth: String = "") -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .list(let start, let items): items.enumerated().flatMap { index, item in lines(item.blocks, depth + "\(start.map { "\($0 + index)" } ?? "-")\(item.isApart ? "apart" : "")\(item.isLoose && item.blocks.count > 1 ? "loose" : "") ") }
            case .quote(let blocks): lines(blocks, depth + "> ")
            default: [depth + "\(block)"]
            }
        }
    }

    @Test func nothingAboveTheEndChanges() {
        var old: [String] = [], jumps: [String] = [], text = ""
        for letter in Self.reply {
            text.append(letter)
            let new = lines(Markdown(Markdown.closed(text)).blocks)
            for index in 0..<max(0, old.count - 1) where index >= new.count || old[index] != new[index] {
                jumps.append("after \(text.suffix(18).debugDescription): \(old[index].prefix(90)) -> \(index < new.count ? String(new[index].prefix(90)) : "gone")")
                break
            }
            if new.count < old.count { jumps.append("after \(text.suffix(18).debugDescription): \(old.count) -> \(new.count), lost \(old.last!.prefix(90))") }
            old = new
        }
        if !jumps.isEmpty { print("JUMPS \(jumps.count)\n" + jumps.joined(separator: "\n")) }
        #expect(jumps.isEmpty)
    }
}
