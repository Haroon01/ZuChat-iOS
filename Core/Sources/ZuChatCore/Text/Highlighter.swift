import Foundation

/// Colours for code. Good enough for reading: it knows words, strings, numbers and comments, not grammar.
public enum Highlighter {
    public enum Kind: Sendable { case keyword, string, number, comment, function, type }
    public struct Token: Sendable { public var range: Range<String.Index>; public var kind: Kind }

    private struct Rules: Sendable {
        var regex: NSRegularExpression
        var kinds: [Kind]
        var keywords: Set<String> = []
        var ignoresCase = false
    }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }

    private static let strings = #""(?:\\.|[^"\\\n])*"?|'(?:\\.|[^'\\\n])*'?"#
    private static let number = #"(?<![\w.])(?:0[xX][\da-fA-F_]+|0[bB][01_]+|\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?)\w*"#

    private static func code(comments: String, strings: String = strings, _ keywords: String, ignoresCase: Bool = false) -> Rules {
        Rules(
            regex: regex("(\(comments))|(\(strings))|(\(number))|([@#$]?[A-Za-z_][\\w]*)(?=\\s*(\\()?)"),
            kinds: [.comment, .string, .number], keywords: Set(keywords.split(separator: " ").map(String.init)), ignoresCase: ignoresCase
        )
    }

    private static let slashes = #"//[^\n]*|/\*(?s:.*?)(?:\*/|\z)"#
    private static let hash = #"(?<![\w$])#[^\n]*"#
    private static let common = "if else for while do switch case default break continue return new class struct enum interface "
        + "extends implements import package public private protected static final const void this super null true false try catch "
        + "finally throw throws in is as async await yield var let function int long float double char bool boolean string "

    private static let families: [(names: Set<String>, rules: Rules)] = [
        (["python", "py"], code(
            comments: hash, strings: #"[rbfuRBFU]{0,2}(?:"""(?s:.*?)(?:"""|\z)|'''(?s:.*?)(?:'''|\z)|"(?:\\.|[^"\\\n])*"?|'(?:\\.|[^'\\\n])*'?)"#,
            "and as assert async await break class continue def del elif else except finally for from global if import in is lambda "
                + "nonlocal not or pass raise return try while with yield match case None True False self"
        )),
        (["swift"], code(comments: slashes, strings: #""""(?s:.*?)(?:"""|\z)|"(?:\\.|[^"\\\n])*"?"#, common
            + "func init deinit guard protocol extension where some any inout mutating nonisolated actor internal fileprivate open "
            + "lazy weak unowned override self Self nil defer repeat rethrows throws associatedtype typealias subscript get set")),
        (["kotlin", "kt", "java", "scala", "groovy", "gradle"], code(comments: slashes, common
            + "fun val when object companion data sealed override open internal abstract suspend by lateinit init typealias instanceof "
            + "synchronized volatile transient native byte short def trait with match inline reified")),
        (["javascript", "js", "typescript", "ts", "jsx", "tsx", "vue", "svelte"], code(
            comments: slashes, strings: strings + #"|`(?:\\.|[^`\\])*`?"#, common
                + "typeof instanceof delete of export from undefined type declare readonly namespace keyof infer never any unknown number "
                + "constructor get set debugger with")),
        (["c", "cpp", "c++", "h", "hpp", "cs", "csharp", "objc", "objective-c", "dart", "php", "glsl"], code(
            comments: slashes, common + "unsigned signed short auto extern register sizeof typedef union volatile inline namespace using "
                + "template typename virtual override operator delete nullptr constexpr include define ifdef ifndef endif #include "
                + "#define #if #ifdef #ifndef #endif #else foreach out ref params readonly get set echo fn require use")),
        (["go", "golang"], code(comments: slashes, strings: strings + "|`[^`]*`?",
            "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return "
                + "select struct switch type var nil true false iota string int int64 float64 bool byte rune error")),
        (["rust", "rs"], code(comments: slashes, strings: #"b?"(?:\\.|[^"\\])*"?|'(?:\\.|[^'\\\n])'"#,
            "as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref "
                + "return self Self static struct super trait true type unsafe use where while i32 i64 u8 u32 u64 usize f32 f64 bool str")),
        (["bash", "sh", "shell", "zsh", "console", "powershell", "ps1", "dockerfile", "makefile", "fish"], code(
            comments: hash, "if then else elif fi for in do done while until case esac function return exit export local readonly set "
                + "unset source alias echo cd sudo FROM RUN CMD COPY ADD ENV WORKDIR EXPOSE ENTRYPOINT ARG true false")),
        (["ruby", "rb", "elixir", "perl", "r"], code(comments: hash,
            "def end class module if elsif else unless while until for in do begin rescue ensure return yield self nil true false and or "
                + "not then case when require include attr_accessor puts function NULL TRUE FALSE library my sub use")),
        (["yaml", "yml", "toml", "ini", "properties", "conf"], Rules(
            regex: regex("(\(hash)|(?m:^;[^\\n]*))|(\(strings))|(\(number))|((?m:^)[ \\t]*(?:- )?[\\w.\\-/]+(?=\\s*[:=])|(?m:^)\\[[^\\]\\n]*\\])"),
            kinds: [.comment, .string, .number, .type]
        )),
        (["json", "jsonc", "json5"], Rules(
            regex: regex("(\(slashes))|(\"(?:\\\\.|[^\"\\\\\\n])*\"(?=\\s*:))|(\"(?:\\\\.|[^\"\\\\\\n])*\"?)|(-?\\b\\d[\\d.eE+-]*)|\\b(true|false|null)\\b"),
            kinds: [.comment, .type, .string, .number, .keyword]
        )),
        (["html", "xml", "svg", "plist", "xhtml"], Rules(
            regex: regex(#"(<!--(?s:.*?)(?:-->|\z))|(</?[\w:!?.-]+|/?\??>)|([\w:.-]+)(?==["'])|(?<==)("[^"]*"?|'[^']*'?)"#),
            kinds: [.comment, .keyword, .type, .string]
        )),
        (["css", "scss", "less"], Rules(
            regex: regex(#"(/\*(?s:.*?)(?:\*/|\z))|("[^"\n]*"?|'[^'\n]*'?)|(#[0-9a-fA-F]{3,8}\b|(?<![\w-])-?\d*\.?\d+(?:%|[a-z]+)?)|([\w-]+)(?=\s*:[^{}]*[;}\n])|(@[\w-]+|[.#]?[\w-]+(?=[^;{}]*\{))"#),
            kinds: [.comment, .string, .number, .type, .keyword]
        )),
        (["sql", "mysql", "postgresql", "sqlite"], code(comments: #"--[^\n]*|/\*(?s:.*?)(?:\*/|\z)"#,
            "select from where insert into values update set delete create table drop alter add column primary key foreign references join "
                + "left right inner outer full on group by order having limit offset union all distinct as and or not null is in like between "
                + "exists case when then else end index view default unique constraint begin commit rollback with asc desc int integer text "
                + "varchar date timestamp boolean count sum avg min max", ignoresCase: true)),
        (["diff", "patch"], Rules(
            regex: regex(#"(?m)(^\+[^\n]*)|(^-[^\n]*)|(^@@[^\n]*|^diff [^\n]*|^index [^\n]*)"#), kinds: [.string, .number, .keyword]
        )),
    ]

    public static func tokens(_ code: String, language: String) -> [Token] {
        let name = language.lowercased()
        // Very long code stays plain, so that scrolling stays smooth
        guard code.utf8.count < 60_000, let rules = families.first(where: { $0.names.contains(name) })?.rules else { return [] }
        var tokens: [Token] = []
        for match in rules.regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            func range(_ group: Int) -> Range<String.Index>? {
                group < match.numberOfRanges ? Range(match.range(at: group), in: code) : nil
            }
            if let index = rules.kinds.indices.first(where: { range($0 + 1) != nil }) {
                tokens.append(Token(range: range(index + 1)!, kind: rules.kinds[index]))
            } else if let place = range(4) {
                let word = rules.ignoresCase ? code[place].lowercased() : String(code[place])
                if rules.keywords.contains(word) {
                    tokens.append(Token(range: place, kind: .keyword))
                } else if range(5) != nil {
                    tokens.append(Token(range: place, kind: .function))
                } else if word.first?.isUppercase == true || word.first == "@" {
                    tokens.append(Token(range: place, kind: .type))
                }
            }
        }
        return tokens
    }
}
