import SwiftUI
import ZuChatCore

struct ThemePage: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var engine = engine
        let palette = $engine.settings.palette
        Page("Theme") {
            Section {
                preview.listRowInsets(EdgeInsets()).listRowBackground(theme.background)
            }
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                    dot("Automatic", nil, theme.isDark ? .white : .black)
                    ForEach(Theme.accents) { dot($0.name, $0.id, $0.color) }
                }
                .padding(.vertical, 6)
                ColorPicker("Custom colour", selection: Binding { theme.accent } set: { engine.settings.palette.accent = RGB($0).argb }, supportsOpacity: false)
                if engine.settings.palette.accent != nil { optional("Different accent in dark mode", palette.accentDark, theme.accent) }
            } header: { Text("Accent colour") } footer: { Text("Only for what can be pressed. The first one is black or white, like the buttons of iOS.") }
            Section {
                optional("My message bubbles", palette.bubble, theme.bubble)
                optional("Text in my messages", palette.bubbleText, theme.bubbleText)
                optional("Background", palette.background, theme.background)
            } header: { Text("More colours") } footer: { Text("Off means the colours of Messages. One background colour serves both modes: it is darkened in dark mode.") }
            Section {
                SwitchRow("Pure black dark mode", "A black background saves power on this screen", isOn: palette.pureBlack)
                SwitchRow("Tint the glass", "Give the message box and buttons a touch of a chosen accent colour", isOn: palette.tintsGlass)
                SliderRow(title: "Glass opacity", detail: "From clear to solid. 25% is the normal glass of iOS.", value: palette.glassOpacity, range: 0...1, step: 0.05)
            }
            Section {
                Button("Reset colours", role: .destructive) {
                    withAnimation {
                        engine.settings.palette = Palette(raw: [:])
                    }
                }
            }
        }
    }

    private func dot(_ name: String, _ value: Int?, _ color: Color) -> some View {
        let isSelected = engine.settings.palette.accent.map { $0 & 0xFFFFFF } == value
        return Button {
            withAnimation {
                engine.settings.palette.accent = value.map { 0xFF00_0000 | $0 }
                engine.settings.palette.accentDark = nil
            }
        } label: {
            Circle().fill(color).frame(width: 44, height: 44)
                .overlay { if isSelected { Image(systemName: "checkmark").font(.headline).foregroundStyle(theme.onAccent) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func optional(_ title: String, _ value: Binding<Int?>, _ current: Color) -> some View {
        HStack {
            Toggle(title, isOn: Binding { value.wrappedValue != nil } set: { value.wrappedValue = $0 ? RGB(current).argb : nil })
            if value.wrappedValue != nil {
                ColorPicker(title, selection: Binding { value.wrappedValue.map { RGB($0).color } ?? current } set: { value.wrappedValue = RGB($0).argb }, supportsOpacity: false).labelsHidden()
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What colour is the sky?")
                .foregroundStyle(theme.bubbleText)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.bubble.opacity(theme.bubbleOpacity), in: BubbleShape(isSent: true))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text("Blue by day, thanks to scattered sunlight.")
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.reply.opacity(theme.bubbleOpacity), in: BubbleShape(isSent: false))
            HStack {
                Text("Chat with AI").foregroundStyle(.tertiary)
                Spacer()
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.bubbleText).frame(width: 32, height: 32).background(theme.bubble, in: .circle)
            }
            .padding(8)
            .padding(.leading, 8)
            .glassEffect(theme.glass, in: .capsule)
        }
        .padding(16)
        .accessibilityHidden(true)
    }
}
