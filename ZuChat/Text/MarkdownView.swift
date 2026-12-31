import SwiftUI
import ZuChatCore

struct MarkdownView: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let text: String
    var isWriting = false
    var scale = 1.0
    /// Its letters can be felt as they appear
    var isFelt = false
    @Environment(\.chatScroll) private var scroll
    @State private var pace = Pace()

    var body: some View {
        let display = engine.settings.display
        let growing = pace.shown ?? (isWriting ? "" : nil)
        let blocks = Self.blocks(growing.map(Markdown.closed) ?? text, maths: display.maths, quotes: display.highlightsQuotes, keeps: growing == nil)
        BlocksView(blocks: blocks, size: theme.fontSize * scale, tail: scale == 1 ? pace.tail : 0)
            .onChange(of: text, initial: true) {
                if isFelt { pace.onLetters = { [engine, scroll] in if engine.settings.display.haptics { scroll?.pulse() } } }
                pace.isUnseen = { [weak scroll] in scroll?.hidesEnd ?? false }
                pace.follow(text, isWriting: isWriting)
            }
            .onChange(of: isWriting) { pace.follow(text, isWriting: isWriting) }
            .onDisappear { pace.stop() }
    }

    private final class Parsed { let blocks: [Block]; init(_ blocks: [Block]) { self.blocks = blocks } }
    private static let cache = NSCache<NSString, Parsed>()

    private static func blocks(_ text: String, maths: Bool, quotes: Bool, keeps: Bool) -> [Block] {
        let key = "\(maths)\(quotes)\(text)" as NSString
        if let parsed = cache.object(forKey: key) { return parsed.blocks }
        let blocks = Markdown(text, maths: maths, quotes: quotes).blocks
        if keeps { cache.setObject(Parsed(blocks), forKey: key) }
        return blocks
    }
}

private struct BlocksView: View {
    let blocks: [Block]
    let size: Double
    var spacing: Double?
    /// Letters at the end that are still fading in
    var tail = 0
    @Environment(\.selectsText) private var selectsText

    var body: some View {
        VStack(alignment: .leading, spacing: spacing ?? size * 0.7) {
            if selectsText {
                ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                    if TextMaker.isText(piece[0]) { JoinedText(blocks: piece, size: size, gap: spacing ?? size * 0.7) } else { BlockView(block: piece[0], size: size) }
                }
            } else {
                ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                    BlockView(block: block, size: size, tail: index == blocks.count - 1 ? tail : 0).equatable()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Paragraphs, titles and lists that follow each other, to select across all of them
    private var pieces: [[Block]] {
        var result: [[Block]] = []
        for block in blocks {
            if let last = result.last, TextMaker.isText(last[0]), TextMaker.isText(block) { result[result.count - 1].append(block) } else { result.append([block]) }
        }
        return result
    }
}

private struct JoinedText: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @Environment(\.isQuoted) private var isQuoted
    let blocks: [Block]
    let size: Double
    let gap: Double

    var body: some View {
        let above: Double = if case .heading(let level, _) = blocks[0] { level < 3 ? 6 : 2 } else { 0 }
        SelectedText(text: TextMaker(display: engine.settings.display, theme: theme, size: size, isQuoted: isQuoted).text(blocks, gap: gap)).padding(.top, above)
    }
}

private struct BlockView: View, Equatable {
    @Environment(\.theme) private var theme
    let block: Block
    let size: Double
    var tail = 0

    nonisolated static func == (a: BlockView, b: BlockView) -> Bool { a.block == b.block && a.size == b.size && a.tail == b.tail }

    var body: some View {
        switch block {
        case .paragraph(let runs):
            RunsText(runs: runs, size: size, tail: tail)
        case .heading(let level, let runs):
            RunsText(runs: runs, size: size * TextMaker.heading(level), weight: .bold)
                .padding(.top, level < 3 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
        case .code(let language, let text, let isClosed):
            if language.lowercased() == "mermaid", isClosed {
                MermaidView(code: text)
            } else {
                CodeBlock(code: text, language: language, isClosed: isClosed)
            }
        case .math(let latex): MathBlock(latex: latex, size: size)
        case .image(let url, let title): PictureTile(url: url, title: title)
        case .quote(let blocks):
            BlocksView(blocks: blocks, size: size)
                .environment(\.isQuoted, true)
                .foregroundStyle(theme.quiet)
                .padding(.leading, 14)
                .overlay(alignment: .leading) { Capsule().fill(theme.accent.opacity(0.4)).frame(width: 4) }
        case .list(let start, let items):
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: size * 0.45) {
                        marker(start.map { $0 + index }, item.done)
                        BlocksView(blocks: item.blocks, size: size, spacing: size * (item.isLoose ? 0.7 : 0.35))
                    }
                    .padding(.top, index == 0 ? 0 : size * (item.isApart ? 0.7 : 0.35))
                }
            }
        case .table(let table): TableBlock(table: table, size: size)
        case .details(let title, let blocks): DetailsBlock(title: title, blocks: blocks, size: size)
        case .rule: Divider().padding(.vertical, 4)
        }
    }

    @ViewBuilder private func marker(_ number: Int?, _ done: Bool?) -> some View {
        if let done {
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .font(.system(size: size))
                .foregroundStyle(done ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary))
        } else if let number {
            Text("\(number).").font(theme.chatFont.monospacedDigit()).foregroundStyle(.secondary)
        } else {
            Text("•").font(theme.chatFont.bold()).foregroundStyle(.secondary)
        }
    }
}

private struct DetailsBlock: View {
    let title: [Run]
    let blocks: [Block]
    let size: Double
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            BlocksView(blocks: blocks, size: size).padding(.top, 8)
        } label: { RunsText(runs: title, size: size, weight: .medium) }
    }
}

private struct TableBlock: View {
    @Environment(\.theme) private var theme
    let table: Block.Table
    let size: Double
    /// Of the table, and of the part of it that can be seen
    @State private var width = 0.0
    @State private var room = 0.0

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                row(table.header, isHeader: true).background(theme.code)
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, cells in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    row(cells, isHeader: false)
                }
            }
            .clipShape(.rect(cornerRadius: Corner.block))
            .overlay { RoundedRectangle(cornerRadius: Corner.block).strokeBorder(.quaternary) }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { room = $0 }
        .overlay(alignment: .topLeading) {
            if width > 0, room > 0 {
                CopyButton(title: "Copy Table") { Clipboard.copy(table) }
                    // The titles of a wide table pass below it
                    .background { if width > room + 1 { Circle().fill(.regularMaterial).padding(5) } }
                    .frame(width: min(width, room), alignment: .trailing)
            }
        }
    }

    private func row(_ cells: [[Run]], isHeader: Bool) -> some View {
        GridRow {
            ForEach(0..<max(table.alignments.count, 1), id: \.self) { column in
                RunsText(runs: cells.indices.contains(column) ? cells[column] : [], size: size * 0.92, weight: isHeader ? .semibold : nil)
                    .frame(maxWidth: 230, alignment: alignment(column))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    // Room for the button
                    .padding(.trailing, isHeader && column == table.alignments.count - 1 ? 24 : 0)
                    .padding(.vertical, 9)
                    .gridColumnAlignment(alignment(column).horizontal)
            }
        }
    }

    private func alignment(_ column: Int) -> Alignment {
        switch table.alignments.indices.contains(column) ? table.alignments[column] : .leading {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// A line of text with its styles, links and formulas
struct RunsText: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let runs: [Run]
    let size: Double
    var weight: Font.Weight?
    var tail = 0
    @Environment(\.selectsText) private var selectsText
    @Environment(\.isQuoted) private var isQuoted

    var body: some View {
        if selectsText {
            SelectedText(text: TextMaker(display: engine.settings.display, theme: theme, size: size, isQuoted: isQuoted).line(runs, size: size, weight: weight == nil ? nil : .semibold))
        } else { plain }
    }

    private var plain: some View {
        text
            .font(font)
            .lineSpacing(size * 0.24)
            .contentTransition(.identity)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var font: Font {
        let font = ChatFonts.font(engine.settings.display, size: size)
        return weight.map(font.weight) ?? font
    }

    private var text: Text {
        var result: Text?
        var line = AttributedString()
        func add(_ text: Text) { result = result.map { Text("\($0)\(text)") } ?? text }
        func flush() {
            if !line.characters.isEmpty { add(Text(line)) }
            line = AttributedString()
        }
        for run in runs {
            if run.isMath, let formula = Formula.inline(run.text, size: size) {
                flush()
                add(Text(Image(uiImage: formula.image)).baselineOffset(-formula.descent).accessibilityLabel(run.text))
            } else {
                if run.style.contains(.code), let color = Self.color(run.text) {
                    var swatch = AttributedString("■ ")
                    swatch.foregroundColor = color
                    line += swatch
                }
                line += styled(run)
            }
        }
        if tail > 0 {
            var place = line.endIndex
            for step in 0..<min(tail, line.characters.count) {
                let before = line.characters.index(before: place)
                line[before..<place].foregroundColor = (line[before..<place].foregroundColor ?? .primary).opacity(Double(step + 1) / Double(tail + 1))
                place = before
            }
        }
        flush()
        return result ?? Text("")
    }

    private func styled(_ run: Run) -> AttributedString {
        var text = AttributedString(run.text)
        var intent: InlinePresentationIntent = []
        if run.style.contains(.bold) { intent.insert(.stronglyEmphasized) }
        if run.style.contains(.italic) { intent.insert(.emphasized) }
        if !intent.isEmpty { text.inlinePresentationIntent = intent }
        if run.style.contains(.strike) { text.strikethroughStyle = .single }
        if run.style.contains(.underline) { text.underlineStyle = .single }
        if run.style.contains(.code) || run.isMath {
            text.font = .system(size: size * 0.9, design: .monospaced)
            text.backgroundColor = theme.code
        }
        if run.style.contains(.sub) || run.style.contains(.sup) {
            text.font = .system(size: size * 0.72)
            text.baselineOffset = run.style.contains(.sub) ? -size * 0.18 : size * 0.36
        }
        if run.style.contains(.quoted) { text.foregroundColor = theme.accent }
        if let link = run.link {
            if run.text.hasPrefix("citation,") {
                text = AttributedString(" [\(run.text.dropFirst(9))]")
                text.font = .system(size: size * 0.72)
                text.link = URL(string: "zuchat-citation:\(link)")
            } else {
                text.link = URL(string: link)
                text.foregroundColor = theme.link
                text.underlineStyle = .single
            }
        }
        return text
    }

    /// `#FF8800` and `rgb(1, 2, 3)` show their colour
    static func color(_ text: String) -> Color? {
        if let match = text.wholeMatch(of: /#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})(?:[0-9a-fA-F]{2})?/) {
            var hex = String(match.output.1)
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            return Int(hex, radix: 16).map { RGB($0).color }
        }
        if let match = text.wholeMatch(of: /rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,[^()]*)?\)/) {
            let values = [match.output.1, match.output.2, match.output.3].map { min(Int($0) ?? 0, 255) }
            return RGB(values[0] << 16 | values[1] << 8 | values[2]).color
        }
        return nil
    }
}
