import SwiftMath
import SwiftUI
import ZuChatCore

/// Formulas drawn as pictures that take the colour of the text around them
enum Formula {
    final class Drawn {
        let image: UIImage
        let descent: Double
        init(_ image: UIImage, _ descent: Double) {
            self.image = image
            self.descent = descent
        }
    }

    private static let cache = NSCache<NSString, Drawn>()
    private static var broken: Set<String> = []

    static func inline(_ latex: String, size: Double) -> Drawn? {
        guard let drawn = draw(latex, size: size, isBlock: false) else { return nil }
        // Text cannot scroll sideways, so a long formula is made to fit a line
        let widest = 320.0
        return drawn.image.size.width <= widest ? drawn : draw(latex, size: max(size * widest / drawn.image.size.width, size * 0.55), isBlock: false)
    }

    static func draw(_ latex: String, size: Double, isBlock: Bool) -> Drawn? {
        let key = "\(isBlock) \(size) \(latex)" as NSString
        if let drawn = cache.object(forKey: key) { return drawn }
        guard !broken.contains(latex) else { return nil }
        var math = MathImage(latex: clean(latex), fontSize: size * 1.08, textColor: .black, labelMode: isBlock ? .display : .text, textAlignment: .left)
        guard case (_, let image?, let layout?) = math.asImage() else {
            broken.insert(latex)
            return nil
        }
        let drawn = Drawn(image.withRenderingMode(.alwaysTemplate), layout.descent)
        cache.setObject(drawn, forKey: key)
        return drawn
    }

    /// Models write commands from fuller LaTeX packages that mean the same as a basic one
    private static func clean(_ latex: String) -> String {
        var text = latex
        for (from, to) in [
            ("\\dfrac", "\\frac"), ("\\tfrac", "\\frac"), ("\\tag", "\\quad\\text"), ("\\operatorname", "\\mathrm"), ("\\boldsymbol", "\\mathbf"),
            ("\\bm", "\\mathbf"), ("\\lvert", "|"), ("\\rvert", "|"), ("\\lVert", "\\|"), ("\\rVert", "\\|"), ("\\implies", "\\Rightarrow"),
            ("\\iff", "\\Leftrightarrow"), ("\\nonumber", ""), ("\\displaystyle", ""), ("\\bigl", "\\left"), ("\\bigr", "\\right"),
        ] where text.contains(from) {
            text = text.replacingOccurrences(of: "\\\(from)(?![a-zA-Z])", with: NSRegularExpression.escapedTemplate(for: to), options: .regularExpression)
        }
        return text
    }
}

struct MathBlock: View {
    let latex: String
    let size: Double

    var body: some View {
        if let formula = Formula.draw(latex, size: size * 1.1, isBlock: true) {
            ScrollView(.horizontal, showsIndicators: false) {
                Image(uiImage: formula.image).padding(.vertical, 6)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .defaultScrollAnchor(.center, for: .alignment)
            .contextMenu { Button("Copy LaTeX", systemImage: "doc.on.doc") { UIPasteboard.general.string = latex } }
            .accessibilityElement()
            .accessibilityLabel(latex)
        } else {
            CodeBlock(code: latex, language: "latex", isClosed: true)
        }
    }
}
