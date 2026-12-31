import SwiftUI
import UniformTypeIdentifiers
import ZuChatCore

struct CodeBlock: View {
    @Environment(Engine.self) private var engine
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.theme) private var theme
    let code: String
    let language: String
    var isClosed = true
    @State private var isOpen: Bool?
    @State private var isSaving = false
    @State private var showsPreview = false

    private static let collapsedLines = 8

    var body: some View {
        let display = engine.settings.display
        let lineCount = code.utf8.reduce(1) { $1 == 10 ? $0 + 1 : $0 }
        let canCollapse = lineCount > Self.collapsedLines
        let isShort = canCollapse && isClosed && !(isOpen ?? !display.codeCollapses)
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text(language.nonBlank ?? "text").font(.caption.monospaced()).foregroundStyle(.secondary)
                Spacer()
                if ["html", "svg"].contains(language.lowercased()), isClosed {
                    button("Preview", "eye") { showsPreview = true }
                }
                button("Save", "square.and.arrow.down") { isSaving = true }
                CopyButton(title: "Copy Code") { Clipboard.copy(code) }
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .background(.primary.opacity(0.05))
            CodeText(
                code: isShort ? code.split(separator: "\n", omittingEmptySubsequences: false).prefix(Self.collapsedLines).joined(separator: "\n") : code,
                language: language, wraps: display.codeWraps, showsNumbers: display.codeLineNumbers, size: theme.fontSize * 0.8
            )
            .mask {
                LinearGradient(colors: [.black, .black, isShort ? .clear : .black], startPoint: .top, endPoint: .bottom)
            }
            if canCollapse, isClosed {
                Button { withAnimation(.snappy) { isOpen = isShort } } label: {
                    Label(isShort ? "Expand" : "Collapse", systemImage: isShort ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .background(theme.code)
        .clipShape(.rect(cornerRadius: Corner.block))
        .fileExporter(
            isPresented: $isSaving, document: TextFile(text: code), contentType: .plainText,
            defaultFilename: "code.\(Self.suffix(language))"
        ) { _ in }
        .sheet(isPresented: $showsPreview) { WebPage(html: code, title: "Preview") }
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).modifier(SmallIcon())
    }

    private static func suffix(_ language: String) -> String {
        let names = [
            "python": "py", "javascript": "js", "typescript": "ts", "kotlin": "kt", "rust": "rs", "ruby": "rb", "bash": "sh", "shell": "sh",
            "csharp": "cs", "c++": "cpp", "markdown": "md", "yaml": "yml", "golang": "go", "": "txt", "text": "txt", "plaintext": "txt",
        ]
        let name = language.lowercased()
        return names[name] ?? (name.allSatisfy { $0.isLetter || $0.isNumber } ? name : "txt")
    }
}

/// A small icon on code or a table
private struct SmallIcon: ViewModifier {
    func body(content: Content) -> some View {
        content
            .labelStyle(.iconOnly)
            .font(.footnote)
            .frame(width: 32, height: 32)
            .contentShape(.circle)
            .buttonStyle(Springy())
            .padding(3)
            .foregroundStyle(.secondary)
            .contentTransition(.symbolEffect(.replace))
    }
}

/// Shows for a moment that it was copied
struct CopyButton: View {
    let title: String
    let action: () -> Void
    @State private var isCopied = false

    var body: some View {
        Button(title, systemImage: isCopied ? "checkmark" : "square.on.square") {
            action()
            isCopied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                isCopied = false
            }
        }
        .modifier(SmallIcon())
    }
}

struct TextFile: FileDocument {
    static let readableContentTypes = [UTType.plainText]
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

private struct CodeText: View {
    @Environment(\.theme) private var theme
    let code: String
    let language: String
    let wraps: Bool
    let showsNumbers: Bool
    let size: Double
    @Environment(\.selectsText) private var selectsText

    var body: some View {
        let text = highlighted
        if wraps {
            if showsNumbers {
                // Each line on its own, so that its number stays next to it
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines(text).enumerated()), id: \.offset) { index, line in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            number("\(index + 1)").frame(minWidth: size * 1.6, alignment: .trailing)
                            Text(line).font(font).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(14)
            } else {
                Group { if selectsText { SelectedText(text: TextMaker.code(text, size: size), isCode: true) } else { Text(text).font(font).lineSpacing(3) } }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                if showsNumbers {
                    let count = code.split(separator: "\n", omittingEmptySubsequences: false).count
                    number((1...max(count, 1)).map(String.init).joined(separator: "\n"))
                        .lineSpacing(3)
                        .multilineTextAlignment(.trailing)
                        .padding(.vertical, 14)
                        .padding(.leading, 12)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    Group { if selectsText { SelectedText(text: TextMaker.code(text, size: size), isCode: true) } else { Text(text).font(font).lineSpacing(3) } }.fixedSize().padding(14)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var font: Font { .system(size: size, design: .monospaced) }

    private func number(_ text: String) -> some View {
        Text(text).font(font).foregroundStyle(.tertiary).accessibilityHidden(true)
    }

    private func lines(_ text: AttributedString) -> [AttributedString] {
        var result: [AttributedString] = [], from = text.startIndex
        while let end = text[from...].characters.firstIndex(of: "\n") {
            result.append(AttributedString(text[from..<end]))
            from = text.characters.index(after: end)
        }
        result.append(AttributedString(text[from...]))
        return result
    }

    private final class Colored { let text: AttributedString; init(_ text: AttributedString) { self.text = text } }
    private static let cache = NSCache<NSString, Colored>()

    private var highlighted: AttributedString {
        let key = "\(theme.isDark)\(language) \(code)" as NSString
        if let colored = Self.cache.object(forKey: key) { return colored.text }
        var text = AttributedString()
        var from = code.startIndex
        for token in Highlighter.tokens(code, language: language) where token.range.lowerBound >= from {
            text += AttributedString(code[from..<token.range.lowerBound])
            var piece = AttributedString(code[token.range])
            piece.foregroundColor = color(token.kind)
            text += piece
            from = token.range.upperBound
        }
        text += AttributedString(code[from...])
        Self.cache.setObject(Colored(text), forKey: key)
        return text
    }

    private func color(_ kind: Highlighter.Kind) -> Color {
        let (light, dark) = switch kind {
        case .keyword: (0xA626A4, 0xC792EA)
        case .string: (0x3E8A2E, 0xA5D68C)
        case .number: (0xB76B01, 0xE5B567)
        case .comment: (0x8A8F98, 0x7F848E)
        case .function: (0x2F6FDB, 0x82AAFF)
        case .type: (0xA5631A, 0xE8BF6A)
        }
        return RGB(theme.isDark ? dark : light).color
    }
}
