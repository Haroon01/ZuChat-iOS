import SwiftUI
import ZuChatCore

/// The colours of iOS, which know by themselves how they look in the dark
struct Theme: Equatable {
    var isDark = false
    var accent = Color.accentColor
    var onAccent = Color.white
    var background = Color(uiColor: .systemBackground)
    /// Behind the cards of the settings pages
    var page = Color(uiColor: .systemGroupedBackground)
    var card = Color(uiColor: .secondarySystemGroupedBackground)
    var drawer = Color(uiColor: .secondarySystemBackground)
    /// Sent messages are blue and replies grey, as in Messages
    var bubble = Color.blue
    var bubbleText = Color.white
    var reply = RGB(0xE9E9EB).color
    /// What is selected, and small shapes behind text
    var fill = Color(uiColor: .systemGray5)
    /// The same on glass, which shines through
    var onGlass = Color(uiColor: .secondarySystemFill)
    var code = Color(uiColor: .secondarySystemBackground)
    var link = Color(uiColor: .link)
    var text = Color.primary
    var chart = Color.accentColor
    /// Text of the second rank that is there to be read, such as thinking
    var quiet = Color.primary.opacity(0.78)
    var glass: Glass = .regular
    var chatFont = Font.body
    var fontSize = 17.0

    init() {}

    /// The same colours as they have to be on a bubble
    func on(sent: Bool) -> Theme {
        var theme = self
        if sent {
            theme.accent = bubbleText
            theme.text = bubbleText
            theme.link = bubbleText
            theme.code = .black.opacity(0.22)
            theme.quiet = bubbleText.opacity(0.85)
        } else { theme.code = background }
        return theme
    }

    /// Glass has no opacity of its own: clear glass, then the usual one, then more and more of the background in it
    private static func glass(_ opacity: Double, over background: Color) -> Glass {
        let usual = Palette.usualGlass
        let base: Glass = opacity < usual ? .clear : .regular
        let solid = opacity < usual ? opacity : (opacity - usual) / (1 - usual) * 0.92
        return solid < 0.01 || opacity == usual ? base : base.tint(background.opacity(solid))
    }

    init(_ settings: ZuChatCore.Settings, isDark: Bool) {
        self.isDark = isDark
        if settings.display.greenBubbles { bubble = .green }
        if isDark {
            reply = RGB(0x262629).color
            // The list and the chat are the same black, and only the outline is between them
            drawer = background
        }
        if isDark, settings.display.greyDark {
            // Without the touch of blue that the greys of iOS have
            background = RGB(0x1E1E1E).color
            (page, drawer) = (background, background)
            card = RGB(0x2B2B2B).color
            reply = RGB(0x333333).color
            fill = RGB(0x3A3A3A).color
            code = RGB(0x2B2B2B).color
        }
        glass = Self.glass(settings.palette.glassOpacity, over: background)
        fontSize = (UIFont.preferredFont(forTextStyle: .body).pointSize * settings.display.fontScale).rounded()
        chatFont = ChatFonts.font(settings.display, size: fontSize)
    }
}

struct RGB: Equatable {
    var red, green, blue: Double

    init(_ rgb: Int) {
        red = Double((rgb >> 16) & 0xFF) / 255
        green = Double((rgb >> 8) & 0xFF) / 255
        blue = Double(rgb & 0xFF) / 255
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

enum ChatFonts {
    static func font(_ display: Display, size: Double) -> Font {
        switch display.font {
        case .system: .system(size: size)
        case .serif: .system(size: size, design: .serif)
        case .monospace: .system(size: size, design: .monospaced)
        case .custom: custom(display).map { .custom($0, fixedSize: size) } ?? .system(size: size)
        }
    }

    private static var names: [String: String] = [:]

    /// Loads the user's font file, once
    static func custom(_ display: Display) -> String? {
        let path = display.fontPath
        if let name = names[path] { return name }
        guard let url = Files(Launch.folder.appending(path: "files")).locate(path) else { return nil }
        guard let fonts = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], let first = fonts.first,
              let name = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        names[path] = name
        return name
    }
}

extension EnvironmentValues {
    @Entry var theme = Theme()
}

/// Gives everything inside the app's colours
struct ThemeReader<Content: View>: View {
    @Environment(Engine.self) private var engine
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder var content: Content

    var body: some View {
        // The sizes below follow the system's text size
        let _ = typeSize
        let theme = Theme(engine.settings, isDark: scheme == .dark)
        content
            .environment(\.theme, theme)
            .environment(\.openURL, WebSheet.action)
    }
}
