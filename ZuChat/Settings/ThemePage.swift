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
            Section("Accent colour") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                    ForEach(Theme.accents, id: \.self) { color in
                        let isSelected = engine.settings.accent & 0xFFFFFF == color
                        Button { withAnimation { engine.settings.accent = 0xFF00_0000 | color } } label: {
                            Circle().fill(RGB(color).vivid).frame(width: 44, height: 44)
                                .overlay { if isSelected { Image(systemName: "checkmark").font(.headline).foregroundStyle(.white) } }
                                .overlay { Circle().strokeBorder(.quaternary) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Accent \(String(color, radix: 16))")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
                ColorPicker("Custom colour", selection: Binding { RGB(engine.settings.accent).color } set: { engine.settings.accent = RGB($0).argb }, supportsOpacity: false)
                optional("Different accent in dark mode", palette.accentDark, theme.accent)
            }
            Section {
                optional("Message bubbles", palette.bubble, theme.bubble)
                optional("Text in my messages", palette.bubbleText, theme.bubbleText)
                optional("Background", palette.background, theme.background)
            } header: { Text("More colours") } footer: { Text("Off means that the colour follows the accent colour. One background colour serves both modes: it is darkened in dark mode.") }
            Section {
                SwitchRow("Pure black dark mode", "A black background saves power on this screen", isOn: palette.pureBlack)
                SwitchRow("Tint the glass", "Give the message box and buttons a touch of the accent colour", isOn: palette.tintsGlass)
                SliderRow(title: "Glass opacity", detail: "From clear to solid. 25% is the normal glass of iOS.", value: palette.glassOpacity, range: 0...1, step: 0.05)
            }
            Section {
                Button("Reset colours", role: .destructive) {
                    withAnimation {
                        engine.settings.accent = ZuChatCore.Settings.defaultAccent
                        engine.settings.palette = Palette(raw: [:])
                    }
                }
            }
        }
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
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(theme.bubble.opacity(theme.bubbleOpacity), in: .rect(topLeadingRadius: Corner.block, bottomLeadingRadius: Corner.block, bottomTrailingRadius: Corner.block, topTrailingRadius: Corner.tail))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text("Blue by day, thanks to scattered sunlight.")
            HStack {
                Text("Chat with AI").foregroundStyle(.tertiary)
                Spacer()
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.onAccent).frame(width: 32, height: 32).background(theme.accent, in: .circle)
            }
            .padding(8)
            .padding(.leading, 8)
            .glassEffect(theme.glass, in: .capsule)
        }
        .padding(16)
        .accessibilityHidden(true)
    }
}
