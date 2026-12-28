import SwiftUI
import ZuChatCore

/// The colours of iOS: greys and the system's own text colours, with the accent only on what can be pressed
struct Theme: Equatable {
    var isDark = false
    /// Without a choice of the user it is black or white, as on the glass buttons of iOS
    var accent = Color.primary
    var onAccent = Color(uiColor: .systemBackground)
    var background = Color(uiColor: .systemBackground)
    /// Behind the cards of the settings pages
    var page = Color(uiColor: .systemGroupedBackground)
    var card = Color(uiColor: .secondarySystemGroupedBackground)
    /// Under the chat, which lies above it
    var drawer = Color(uiColor: .systemGroupedBackground)
    /// Sent messages are blue and replies grey, as in Messages
    var bubble = Color.blue
    var bubbleText = Color.white
    var reply = Color(uiColor: .systemGray5)
    /// What is selected, and small shapes behind text
    var fill = Color(uiColor: .systemGray5)
    var code = Color(uiColor: .secondarySystemBackground)
    /// Black links would not be seen
    var link = Color(uiColor: .link)
    var chart = Color.green
    /// Text of the second rank that is there to be read, such as thinking
    var quiet = Color.primary.opacity(0.78)
    var glass: Glass = .regular
    var chatFont = Font.body
    var fontSize = 17.0
    var bubbleOpacity = 1.0

    struct Accent: Identifiable {
        let name: String
        let id: Int
        let color: Color
    }
    static let accents = [
        Accent(name: "Blue", id: 0x007AFF, color: .blue), Accent(name: "Indigo", id: 0x5856D6, color: .indigo), Accent(name: "Purple", id: 0xAF52DE, color: .purple),
        Accent(name: "Pink", id: 0xFF2D55, color: .pink), Accent(name: "Red", id: 0xFF3B30, color: .red), Accent(name: "Orange", id: 0xFF9500, color: .orange),
        Accent(name: "Yellow", id: 0xFFCC00, color: .yellow), Accent(name: "Green", id: 0x34C759, color: .green), Accent(name: "Teal", id: 0x30B0C7, color: .teal),
    ]

    init() {}

    /// The same colours as they have to be on a bubble
    func on(sent: Bool) -> Theme {
        var theme = self
        if sent {
            theme.accent = bubbleText
            theme.link = bubbleText
            theme.code = .black.opacity(0.22)
            theme.quiet = bubbleText.opacity(0.85)
        } else { theme.code = background }
        return theme
    }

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
        var chosen: RGB?
        if let light = palette.accent.map(RGB.init) {
            let main = isDark ? palette.accentDark.map(RGB.init) ?? light.readableOnDark : light
            chosen = main
            // The colours of iOS know by themselves how they look in the dark
            let own = isDark && palette.accentDark != nil ? nil : Self.accents.first { $0.id == palette.accent.map { $0 & 0xFFFFFF } }
            accent = own?.color ?? main.color
            onAccent = main.luminance > 0.65 ? .black : .white
            link = accent
            chart = accent
        } else {
            accent = isDark ? .white : .black
            onAccent = isDark ? .black : .white
        }
        if isDark {
            // What lies higher is lighter: the list, the chat above it, and cards above that
            drawer = .black
            background = (palette.pureBlack ? RGB(0x000000) : RGB(0x1C1C1E)).color
            page = .black
            card = RGB(0x1C1C1E).color
            code = (palette.pureBlack ? RGB(0x1C1C1E) : RGB(0x2C2C2E)).color
            reply = (palette.pureBlack ? RGB(0x262628) : RGB(0x313133)).color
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
        glass = Self.glass(palette.glassOpacity, over: RGB(background), accent: palette.tintsGlass ? chosen : nil)

        fontSize = (UIFont.preferredFont(forTextStyle: .body).pointSize * settings.display.fontScale).rounded()
        chatFont = ChatFonts.font(settings.display, size: fontSize)
    }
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
            .toggleStyle(GreenSwitch())
    }
}

/// Switches stay green, as everywhere on iOS
private struct GreenSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Toggle(configuration).toggleStyle(.switch).tint(.green) }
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
