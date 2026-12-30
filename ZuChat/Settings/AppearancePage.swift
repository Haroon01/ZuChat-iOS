import SwiftUI
import ZuChatCore

struct AppearancePage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @State private var importsFont = false

    var body: some View {
        @Bindable var engine = engine
        let display = $engine.settings.display, shown = engine.settings.display
        Page("Appearance") {
            Section { ChatPreview().listRowBackground(theme.background) }
            Section {
                Picker("Your Messages", selection: display.greenBubbles) {
                    Text("Blue").tag(false)
                    Text("Green").tag(true)
                }
                Picker("Dark Mode", selection: display.greyDark) {
                    Text("Black").tag(false)
                    Text("Dark Grey").tag(true)
                }
                SliderRow(title: "Glass", value: $engine.settings.palette.glassOpacity, range: 0...1, step: 0.05)
            } header: { Text("Colours") } footer: { Text("Messages is blue for iMessage and green for texts. Dark Mode is what the app looks like while your iPhone is dark. Glass is as usual on iOS at 25%, and more solid above that.") }
            Section("Text") {
                HStack(spacing: 10) {
                    font("Default", .system)
                    font("Serif", .serif)
                    font("Monospace", .monospace)
                    font("Custom", .custom)
                }
                if shown.font == .custom {
                    HStack {
                        RowLabel("Custom Font", shown.fontName.nonBlank ?? "A .ttf, .otf or .ttc file")
                        Spacer()
                        Button("Import custom font", systemImage: "folder") { importsFont = true }
                        if !shown.fontPath.isEmpty {
                            Button("Remove custom font", systemImage: "trash", role: .destructive) {
                                engine.store.files.delete(shown.fontPath)
                                engine.settings.display.fontPath = ""
                                engine.settings.display.fontName = ""
                            }
                        }
                    }
                    .iconInRow()
                }
                SliderRow(title: "Size", value: display.fontScale, range: 0.5...2, step: 0.05)
            }
            Section {
                SwitchRow("Bubbles Around Replies", isOn: display.replyBubble)
                if shown.replyBubble { SwitchRow("Split Replies by Paragraph", isOn: display.splitsBubbles) }
                Picker("Thinking and Tools", selection: display.thinkingStyle) {
                    Text("Card").tag(ThinkingStyle.card)
                    Text("Text").tag(ThinkingStyle.text)
                }
                SwitchRow("Cost and Speed", isOn: display.showsTokens)
                SwitchRow("Context and Cost at the Top", isOn: display.showsContext)
                SwitchRow("Formulas", isOn: display.maths)
                SwitchRow("Highlight Quotes", isOn: display.highlightsQuotes)
            } header: { Text("In a Chat") } footer: { Text("Highlighted quotes are blue, so that dialogue stands out.") }
            Section { PageLink("Code Blocks", .codeBlocks) }
        }
        .animation(.smooth, value: shown.replyBubble)
        .animation(.smooth, value: shown.font)
        .fileImporter(isPresented: $importsFont, allowedContentTypes: [.font]) { result in
            guard let url = try? result.get() else { return }
            importFont(url)
        }
    }

    private func font(_ name: String, _ kind: ChatFont) -> some View {
        let isSelected = engine.settings.display.font == kind
        var display = engine.settings.display
        display.font = kind
        return Button { engine.settings.display.font = kind } label: {
            VStack(spacing: 6) {
                Text("Aa").font(ChatFonts.font(display, size: 22))
                Text(name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 68)
            .background(isSelected ? AnyShapeStyle(theme.accent.opacity(0.15)) : AnyShapeStyle(theme.onGlass), in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(isSelected ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.quaternary), lineWidth: isSelected ? 2 : 1) }
            .contentShape(.rect)
        }
        .buttonStyle(Sinking())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func importFont(_ url: URL) {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        let files = engine.store.files, old = engine.settings.display.fontPath
        var display = engine.settings.display
        do {
            display.fontPath = try files.add(url, folder: "fonts")
            guard ChatFonts.custom(display) != nil else {
                files.delete(display.fontPath)
                return app.say("This is not a font that iOS can use")
            }
            display.fontName = url.lastPathComponent
            display.font = .custom
            engine.settings.display = display
            if !old.isEmpty { files.delete(old) }
            app.confirm()
        } catch { app.say("The font could not be imported: \(error.localizedDescription)") }
    }
}

/// Two messages as they look in a chat
private struct ChatPreview: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme

    var body: some View {
        let hasBubble = engine.settings.display.replyBubble
        VStack(spacing: 10) {
            Text("Is this easy to read?")
                .font(theme.chatFont)
                .foregroundStyle(theme.bubbleText)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(theme.bubble, in: .rect(cornerRadius: Corner.block))
                .frame(maxWidth: .infinity, alignment: .trailing)
            MarkdownView(text: "It should be. **Bold**, *italic* and `code` look like this, and “quoted text” like that.")
                .environment(\.theme, hasBubble ? theme.on(sent: false) : theme)
                .padding(.horizontal, hasBubble ? 14 : 0).padding(.vertical, 9)
                .background(hasBubble ? theme.reply : .clear, in: .rect(cornerRadius: Corner.block))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, hasBubble ? 24 : 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview")
    }
}

struct CodeBlocksPage: View {
    @Environment(Engine.self) private var engine

    var body: some View {
        @Bindable var engine = engine
        let display = $engine.settings.display
        Page("Code Blocks") {
            Section { CodeBlock(code: "func greet(_ name: String) -> String {\n    // A comment\n    \"Hello, \\(name)! This is a long line that shows what happens at the edge.\"\n}", language: "swift") }
            Section {
                SwitchRow("Wrap Long Lines", isOn: display.codeWraps)
                SwitchRow("Collapse Long Blocks", isOn: display.codeCollapses)
                SwitchRow("Line Numbers", isOn: display.codeLineNumbers)
            }
        }
    }
}
