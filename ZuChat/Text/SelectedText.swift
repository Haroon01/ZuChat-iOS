import SwiftUI
import ZuChatCore

extension EnvironmentValues {
    /// The text can be selected where it is
    @Entry var selectsText = false
    /// Of a quote, which is paler
    @Entry var isQuoted = false
}

/// Text to select piece by piece, which SwiftUI's own cannot do. It looks like that one and takes its place in the bubble.
struct SelectedText: UIViewRepresentable {
    @Environment(\.theme) private var theme
    let text: NSAttributedString
    var isCode = false

    func makeUIView(context: Context) -> SelectView {
        let view = SelectView()
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.linkTextAttributes = [:]
        view.delegate = view
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: SelectView, context: Context) {
        view.tintColor = UIColor(theme.accent)
        view.isCode = isCode
        if !view.attributedText.isEqual(to: text) { view.attributedText = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SelectView, context: Context) -> CGSize? {
        let room = proposal.width.map { $0.isFinite ? $0 : 10_000 } ?? 10_000
        let size = uiView.sizeThatFits(CGSize(width: max(room, 1), height: .greatestFiniteMagnitude))
        return CGSize(width: min(size.width.rounded(.up), room), height: size.height.rounded(.up))
    }
}

final class SelectView: UITextView, UITextViewDelegate, UIEditMenuInteractionDelegate {
    /// Nothing is selected any more
    var onEmpty: () -> Void = {}
    /// Takes the selected text over into the message box. nil where that is not possible.
    var onQuote: ((String) -> Void)?
    var isCode = false

    func textViewDidChangeSelection(_ view: UITextView) { if isFirstResponder, selectedRange.length == 0 { onEmpty() } }

    /// Formulas and marks are pictures here, but text for others
    override func copy(_ sender: Any?) {
        guard selectedRange.length > 0 else { return }
        Clipboard.copy(attributedText.attributedSubstring(from: selectedRange).plain)
    }

    /// The menu of iOS, with one more
    private func menu(_ suggested: [UIMenuElement]) -> UIMenu {
        guard let onQuote, selectedRange.length > 0 else { return UIMenu(children: suggested) }
        let text = quote(selectedRange)
        return UIMenu(children: [UIAction(title: "Quote", image: UIImage(systemName: "text.quote")) { _ in onQuote(text) }] + suggested)
    }

    /// A link opens in the sheet of the app, as those in other messages
    func textView(_ view: UITextView, primaryActionFor item: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard case .link(let url) = item.content else { return defaultAction }
        return UIAction { _ in WebSheet.open(url) }
    }

    func textView(_ view: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? { menu(suggestedActions) }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? { menu(suggestedActions) }

    private func quote(_ range: NSRange) -> String {
        let text = attributedText.attributedSubstring(from: range).plain
        return isCode ? "```\n\(text)\n```" : text
    }

    /// The paragraph at this point, or all of the code
    func quote(at point: CGPoint) -> String? {
        guard let range = paragraph(at: point) else { return nil }
        return quote(isCode ? NSRange(location: 0, length: attributedText.length) : range).nonBlank
    }

    private lazy var bubble: UIEditMenuInteraction = {
        let menu = UIEditMenuInteraction(delegate: self)
        addInteraction(menu)
        return menu
    }()
    /// The menu stays off this
    private var chosen = CGRect.null

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        chosen.isNull ? CGRect(origin: configuration.sourcePoint, size: .zero) : chosen.insetBy(dx: 0, dy: -12)
    }

    private func paragraph(at point: CGPoint) -> NSRange? {
        let place = CGPoint(x: min(max(point.x, 1), bounds.width - 1), y: min(max(point.y, 1), bounds.height - 1))
        let text = attributedText.string as NSString
        guard text.length > 0, let nearest = closestPosition(to: place) else { return nil }
        let index = min(offset(from: beginningOfDocument, to: nearest), text.length - 1)
        var range = text.paragraphRange(for: NSRange(location: index, length: 0))
        while range.length > 1, text.character(at: range.upperBound - 1) == 10 { range.length -= 1 }
        return range
    }

    /// Selects the paragraph at this point
    func select(at point: CGPoint) {
        becomeFirstResponder()
        guard let range = paragraph(at: point) else { return }
        selectedRange = range
        // With the menu, as after a tap that is held
        guard let start = position(from: beginningOfDocument, offset: range.location), let end = position(from: start, offset: range.length), let whole = textRange(from: start, to: end) else { return }
        chosen = selectionRects(for: whole).map(\.rect).filter { $0.width > 0 }.reduce(CGRect.null) { $0.union($1) }
        let top = firstRect(for: whole)
        bubble.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: top.midX, y: top.minY)))
    }
}

private extension NSAttributedString.Key {
    /// What stands for a picture in the text
    static let meaning = NSAttributedString.Key("meaning")
}

private extension NSAttributedString {
    var plain: String {
        var result = ""
        enumerateAttribute(.meaning, in: NSRange(location: 0, length: length)) { meaning, range, _ in
            result += meaning as? String ?? (string as NSString).substring(with: range)
        }
        // Lines within a paragraph
        return result.replacing("\u{2028}", with: "\n").replacing("\t", with: " ")
    }
}

/// Puts the text of a message together for UIKit, in the same fonts, colours and distances as `BlockView` and `RunsText`
struct TextMaker {
    let display: Display
    let theme: Theme
    let size: Double
    var isQuoted = false

    private var color: UIColor { UIColor(isQuoted ? theme.quiet : theme.text) }

    /// These can be one piece of text
    static func isText(_ block: Block) -> Bool {
        switch block {
        case .paragraph, .heading: true
        case .list(_, let items): items.allSatisfy { !$0.blocks.isEmpty && $0.blocks.allSatisfy(isText) }
        default: false
        }
    }

    private struct Line {
        let text: NSMutableAttributedString
        /// The room above it
        let gap: Double
        let first, indent: Double
        let size: Double
    }

    func text(_ blocks: [Block], gap: Double) -> NSAttributedString {
        let lines = lines(blocks, gap: gap, indent: 0), result = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = line.size * 0.24
            style.firstLineHeadIndent = line.first
            style.headIndent = line.indent
            if line.indent > line.first { style.tabStops = [NSTextTab(textAlignment: .left, location: line.indent)] }
            if index < lines.count - 1 {
                style.paragraphSpacing = max(0, lines[index + 1].gap - style.lineSpacing)
                line.text.append(NSAttributedString(string: "\n", attributes: [.font: font(size)]))
            }
            line.text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.text.length))
            result.append(line.text)
        }
        return result
    }

    private func lines(_ blocks: [Block], gap: Double, indent: Double) -> [Line] {
        blocks.flatMap { block -> [Line] in
            switch block {
            case .paragraph(let runs): return [Line(text: line(runs, size: size), gap: gap, first: indent, indent: indent, size: size)]
            case .heading(let level, let runs):
                let large = size * Self.heading(level)
                return [Line(text: line(runs, size: large, weight: .bold), gap: gap + (level < 3 ? 6 : 2), first: indent, indent: indent, size: large)]
            case .list(let start, let items):
                return items.enumerated().flatMap { index, item -> [Line] in
                    let mark = mark(start.map { $0 + index }, item.done)
                    let side = indent + mark.size().width.rounded(.up) + size * 0.45
                    var own = lines(item.blocks, gap: size * (item.isLoose ? 0.7 : 0.35), indent: side)
                    guard let head = own.first else { return [] }
                    mark.append(NSAttributedString(string: "\t"))
                    mark.append(head.text)
                    own[0] = Line(text: mark, gap: index == 0 ? gap : size * (item.isApart ? 0.7 : 0.35), first: indent, indent: side, size: head.size)
                    return own
                }
            default: return []
            }
        }
    }

    static func heading(_ level: Int) -> Double { [1.5, 1.32, 1.18, 1.08, 1, 1][min(max(level, 1), 6) - 1] }

    private func mark(_ number: Int?, _ done: Bool?) -> NSMutableAttributedString {
        let pale = UIColor(theme.text).withAlphaComponent(0.6)
        if let done {
            let picture = NSTextAttachment()
            let tone = done ? UIColor(theme.accent) : pale
            picture.image = UIImage(systemName: done ? "checkmark.square.fill" : "square", withConfiguration: UIImage.SymbolConfiguration(font: .systemFont(ofSize: size)))?.withTintColor(tone, renderingMode: .alwaysOriginal)
            let text = NSMutableAttributedString(attachment: picture)
            text.addAttributes([.meaning: done ? "[x]" : "[ ]", .font: font(size)], range: NSRange(location: 0, length: text.length))
            return text
        }
        return NSMutableAttributedString(string: number.map { "\($0)." } ?? "•", attributes: [.font: font(size, weight: number == nil ? .bold : nil), .foregroundColor: pale])
    }

    func line(_ runs: [Run], size: Double, weight: UIFont.Weight? = nil) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        for run in runs {
            if run.isMath, let formula = Formula.inline(run.text, size: size) {
                let picture = NSTextAttachment()
                picture.image = formula.image.withTintColor(color, renderingMode: .alwaysOriginal)
                picture.bounds = CGRect(x: 0, y: -formula.descent, width: formula.image.size.width, height: formula.image.size.height)
                let text = NSMutableAttributedString(attachment: picture)
                text.addAttribute(.meaning, value: "$\(run.text)$", range: NSRange(location: 0, length: text.length))
                result.append(text)
                continue
            }
            var traits: UIFontDescriptor.SymbolicTraits = []
            if run.style.contains(.bold) { traits.insert(.traitBold) }
            if run.style.contains(.italic) { traits.insert(.traitItalic) }
            var values: [NSAttributedString.Key: Any] = [.font: font(size, weight: weight, traits: traits), .foregroundColor: color]
            if run.style.contains(.strike) { values[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if run.style.contains(.underline) { values[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if run.style.contains(.code) || run.isMath {
                values[.font] = UIFont.monospacedSystemFont(ofSize: size * 0.9, weight: .regular)
                values[.backgroundColor] = UIColor(theme.code)
                if let tone = RunsText.color(run.text) { result.append(NSAttributedString(string: "■ ", attributes: [.font: font(size), .foregroundColor: UIColor(tone), .meaning: ""])) }
            }
            if run.style.contains(.sub) || run.style.contains(.sup) {
                values[.font] = UIFont.systemFont(ofSize: size * 0.72)
                values[.baselineOffset] = run.style.contains(.sub) ? -size * 0.18 : size * 0.36
            }
            if run.style.contains(.quoted) { values[.foregroundColor] = UIColor(theme.accent) }
            var words = run.text
            if let link = run.link {
                if words.hasPrefix("citation,") {
                    words = " [\(words.dropFirst(9))]"
                    values[.font] = UIFont.systemFont(ofSize: size * 0.72)
                } else {
                    values[.link] = URL(string: link)
                    values[.underlineStyle] = NSUnderlineStyle.single.rawValue
                }
                values[.foregroundColor] = UIColor(theme.link)
            }
            result.append(NSAttributedString(string: words.replacing("\n", with: "\u{2028}"), attributes: values))
        }
        return result
    }

    /// Code with the colours it has already
    static func code(_ text: AttributedString, size: Double) -> NSAttributedString {
        let result = NSMutableAttributedString(), style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        for run in text.runs {
            result.append(NSAttributedString(string: String(text[run.range].characters), attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: size, weight: .regular), .paragraphStyle: style,
                .foregroundColor: run.foregroundColor.map { UIColor($0) } ?? .label,
            ]))
        }
        return result
    }

    private func font(_ size: Double, weight: UIFont.Weight? = nil, traits: UIFontDescriptor.SymbolicTraits = []) -> UIFont {
        let system = UIFont.systemFont(ofSize: size, weight: weight ?? .regular)
        let font: UIFont = switch display.font {
        case .system: system
        case .serif: system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
        case .monospace: .monospacedSystemFont(ofSize: size, weight: weight ?? .regular)
        case .custom: ChatFonts.custom(display).flatMap { UIFont(name: $0, size: size) } ?? system
        }
        guard !traits.isEmpty, let changed = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(traits)) else { return font }
        return UIFont(descriptor: changed, size: size)
    }
}
