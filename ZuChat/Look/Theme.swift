import SwiftUI
import ZuChatCore

/// The colours of the app, made from the accent and the user's changes to it
struct Theme: Equatable {
    var isDark = false
    var accent = Color(white: 0.26)
    var onAccent = Color.white
    var background = Color(uiColor: .systemBackground)
    /// Behind the cards of the settings pages
    var page = Color(uiColor: .systemGroupedBackground)
    var card = Color(uiColor: .secondarySystemGroupedBackground)
    /// User messages, chips and icon circles
    var bubble = Color(uiColor: .secondarySystemBackground)
    var bubbleText = Color.primary
    var code = Color(uiColor: .secondarySystemBackground)
    var drawer = Color(uiColor: .systemBackground)
    var glass: Glass = .regular
    var chatFont = Font.body
    var fontSize = 17.0
    var bubbleOpacity = 1.0
    var highlight: Color { accent }

    static let accents = [0x424242, 0x0A84FF, 0x5E5CE6, 0xBF5AF2, 0xFF2D6F, 0xFF3B30, 0xFF7A00, 0xC99700, 0x1FAF4B, 0x0097B2]

    init() {}

    /// Glass has no opacity of its own: clear glass, then the usual one, then more and more of the background in it
    private static func glass(_ opacity: Double, over background: RGB, accent: RGB?) -> Glass {
        let usual = Palette.usualGlass
        let base: Glass = opacity < usual ? .clear : .regular
        let solid = opacity < usual ? opacity : (opacity - usual) / (1 - usual) * 0.92
        guard let accent else { return solid < 0.01 ? base : base.tint(background.color.opacity(solid)) }
        let share = 0.3, all = solid + share * (1 - solid)
        return base.tint(background.mixed(with: accent, max(0.3, share / all)).color.opacity(all))
    }

    init(_ settings: ZuChatCore.Settings, isDark: Bool) {
        let palette = settings.palette
        self.isDark = isDark
        let light = RGB(settings.accent)
        let main = isDark ? palette.accentDark.map(RGB.init) ?? light.readableOnDark : light
        // The colours offered in the app use the wider range of the screen, which makes them stronger
        accent = Self.accents.contains(settings.accent & 0xFFFFFF) && (!isDark || palette.accentDark == nil) ? main.vivid : main.color
        onAccent = main.luminance > 0.6 ? .black : .white
        if isDark {
            let base = palette.pureBlack ? RGB(0x000000) : RGB(0x1C1C1E)
            background = base.color
            page = base.color
            drawer = (palette.pureBlack ? RGB(0x000000) : RGB(0x242426)).color
            card = (palette.pureBlack ? RGB(0x1C1C1E) : RGB(0x2C2C2E)).color
            code = card
            bubble = base.mixed(with: main, main.isGrey ? 0.2 : 0.42).color
        } else {
            background = .white
            page = RGB(0xF2F2F7).color
            card = .white
            drawer = page
            code = RGB(0xF2F2F7).color
            bubble = RGB(0xFFFFFF).mixed(with: main, main.isGrey ? 0.13 : 0.24).color
        }
        if let own = palette.background.map(RGB.init) {
            // One choice for both modes: darkened when it is dark
            let shade = isDark ? own.darkened : own
            background = shade.color
            page = shade.color
            drawer = shade.color
            card = shade.mixed(with: RGB(0xFFFFFF), isDark ? 0.08 : 0.6).color
            code = shade.mixed(with: isDark ? RGB(0xFFFFFF) : RGB(0x000000), 0.06).color
        }
        if let own = palette.bubble.map(RGB.init) {
            bubble = own.color
            bubbleText = own.luminance > 0.6 ? .black : .white
        }
        if let own = palette.bubbleText.map(RGB.init) { bubbleText = own.color }
        bubbleOpacity = settings.display.bubbleOpacity
        glass = Self.glass(palette.glassOpacity, over: RGB(background), accent: palette.tintsGlass ? main : nil)

        fontSize = (UIFont.preferredFont(forTextStyle: .body).pointSize * settings.display.fontScale).rounded()
        chatFont = ChatFonts.font(settings.display, size: fontSize)
    }

    /// Text in the middle of the accent colour's circle or a similar place
    var soft: Color { bubble }
}

struct RGB: Equatable {
    var red, green, blue: Double

    init(_ argb: Int) {
        red = Double((argb >> 16) & 0xFF) / 255
        green = Double((argb >> 8) & 0xFF) / 255
        blue = Double(argb & 0xFF) / 255
    }

    init(_ color: Color) {
        let resolved = color.resolve(in: EnvironmentValues())
        red = Double(min(max(resolved.red, 0), 1))
        green = Double(min(max(resolved.green, 0), 1))
        blue = Double(min(max(resolved.blue, 0), 1))
    }

    private init(_ red: Double, _ green: Double, _ blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    var vivid: Color { isGrey ? color : Color(.displayP3, red: red, green: green, blue: blue) }
    var isGrey: Bool { max(red, green, blue) - min(red, green, blue) < 0.12 }
    /// As Android stores it
    var argb: Int { 0xFF00_0000 | Int((red * 255).rounded()) << 16 | Int((green * 255).rounded()) << 8 | Int((blue * 255).rounded()) }
    var luminance: Double { 0.299 * red + 0.587 * green + 0.114 * blue }

    func mixed(with other: RGB, _ share: Double) -> RGB {
        RGB(red + (other.red - red) * share, green + (other.green - green) * share, blue + (other.blue - blue) * share)
    }

    /// Greys have to get much lighter. Colours stand out by themselves, and white would only wash them out.
    var readableOnDark: RGB {
        let least = isGrey ? 0.55 : 0.36, wanted = isGrey ? 0.72 : 0.4
        return luminance >= least ? self : mixed(with: RGB(0xFFFFFF), (wanted - luminance) / (1 - luminance))
    }
    var darkened: RGB { luminance <= 0.2 ? self : mixed(with: RGB(0x000000), 1 - 0.13 / luminance) }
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
            .tint(theme.accent)
    }
}

extension ColorMode {
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
