import SwiftUI
import ZuChatCore

/// The message box: text on top, and below it the model, thinking, attachments and send buttons
struct Composer: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    @Bindable var session: Session
    @State private var isFocused = false
    @State private var editsReasoning = false
    @State private var picksModel = false
    @State private var showsMore = false
    let motion: BoxMotion
    @State private var attaching: AttachmentSource?
    /// Waits for the panel to be gone, as iOS shows one thing at a time
    @State private var chosen: AttachmentSource?
    /// The model was offline a moment ago and is asked for again before the message goes out
    @State private var isAsking = false

    var body: some View {
        let model = engine.model(of: session.chat)
        VStack(spacing: 0) {
            if !session.attachments.isEmpty { attachments }
            if app.editing != nil { editingBar } else if let quote = session.quote { quoted(quote) }
            ZStack(alignment: .topLeading) {
                if session.draft.isEmpty {
                    Text("Chat with AI").font(Font(InputBox.font)).foregroundStyle(Color(uiColor: .placeholderText)).padding(.leading, 20).padding(.top, 18).allowsHitTesting(false).accessibilityHidden(true)
                }
                FillsBox {
                    InputBox(motion: motion, text: $session.draft, isFocused: $isFocused, sendsOnReturn: engine.settings.display.sendsOnReturn, isPrivate: engine.settings.usesPrivateKeyboard(for: engine.settings.assistant(session.chat.assistantID).id), onPaste: paste) { send(reply: true) }
                }
            }
            HStack(alignment: .bottom, spacing: 0) {
                ModelPill(model: model, thinking: thinking) { picksModel = true }
                    .listPanel(isPresented: $picksModel) { ModelPicker(selected: model?.id, thinking: thinking) { engine.setModel($0.id, in: session) } }
                Spacer()
                icon("More options", "plus") { showsMore = true }.font(.title3)
                    .glassPanel(isPresented: $showsMore, onClosed: {
                        attaching = chosen
                        chosen = nil
                    }) {
                        MoreSheet(session: session) { source in
                            chosen = source
                            showsMore = false
                        }
                    }
                sendButton
            }
            .buttonStyle(Springy())
            .padding([.horizontal, .bottom], Corner.boxGap)
        }
        .background { BoxGestures(motion: motion, isActive: { [app] in !app.isDrawerOpen && app.path.isEmpty }) { isFocused = $0 } }
        // The gaps between the buttons belong to the box, not to the chat behind it
        .contentShape(.rect(cornerRadius: Corner.box))
        .onTapGesture { isFocused = true }
        .overlay(alignment: .top) { Handle(motion: motion) }
        .modifier(ReachesUp(motion: motion))
        .onGeometryChange(for: Double.self) { $0.size.height } action: { motion.sized($0) }
        .padding(.horizontal, 10)
        .fullScreenCover(isPresented: $editsReasoning) {
            FullScreenEditor(text: Binding { app.editedReasoning ?? "" } set: { app.editedReasoning = $0 }, prompt: "Reasoning content")
        }
        .task(id: [session.draft, session.quote ?? ""]) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { app.saveDrafts() }
        }
        .modifier(AttachmentPickers(source: $attaching, onPick: add))
        .modifier(OfflineAlert(chatID: session.id) { picksModel = true })
        // The cursor is here now, and no longer in a bubble
        .onChange(of: isFocused) { if isFocused { motion.stage?.scroll.endSelection() } }
        .onChange(of: session.draft) { old, new in motion.stage?.typed(old, new) }
        .onChange(of: session.quote) { if session.quote != nil { isFocused = true } }
        .onChange(of: app.editing?.id) { if app.editing != nil { isFocused = true } }
        .onChange(of: session.isRunning, initial: true) { UIApplication.shared.isIdleTimerDisabled = session.isRunning }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var thinking: Binding<ReasoningLevel> {
        Binding { engine.settings.assistant(of: session.chat).reasoning } set: { engine.setReasoning($0, in: session) }
    }

    private func icon(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(.rect).buttonStyle(Springy())
    }

    private var isEmpty: Bool { session.draft.isBlank && session.attachments.isEmpty }

    private var sendButton: some View {
        let stops = session.isRunning && app.editing == nil
        return Button { if stops { engine.stop(session) } else { send(reply: true) } } label: {
            Image(systemName: stops ? "stop.fill" : "arrow.up")
                .font(.system(size: stops ? 16 : 19, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(stops ? .white : isEmpty ? Color.secondary : theme.bubbleText)
                .frame(width: Corner.control * 2, height: Corner.control * 2)
                .background(stops ? AnyShapeStyle(.red) : isEmpty ? AnyShapeStyle(theme.onGlass) : AnyShapeStyle(theme.bubble), in: .circle)
                .animation(.snappy, value: isEmpty)
                .animation(.snappy, value: stops)
                .contentShape(.circle)
        }
        .disabled(isEmpty && !stops)
        // Held, it adds the message without asking for a reply. Letting go then sends nothing more, as the box is empty.
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
            guard !stops, !isEmpty else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            send(reply: false)
        })
        .accessibilityLabel(stops ? "Stop" : "Send")
        .accessibilityAction(named: "Send without a reply") { send(reply: false) }
    }

    private var editingBar: some View {
        HStack {
            Text("Editing").font(.subheadline.weight(.semibold))
            Spacer()
            if app.editedReasoning != nil { Button("Edit reasoning") { editsReasoning = true }.font(.subheadline) }
            icon("Cancel Edit", "xmark") { app.endEditing() }.font(.footnote.weight(.semibold))
        }
        .padding(.leading, 20)
        .padding(.trailing, 4)
        .background(theme.onGlass, in: .rect(topLeadingRadius: Corner.box, bottomLeadingRadius: Corner.tail, bottomTrailingRadius: Corner.tail, topTrailingRadius: Corner.box))
    }

    /// What the message is about, until it is sent
    private func quoted(_ quote: String) -> some View {
        HStack(spacing: 10) {
            Capsule().fill(theme.accent.opacity(0.6)).frame(width: 3).padding(.vertical, 9)
            // Without the marks around code
            Text(quote.split(separator: "\n").filter { !$0.hasPrefix("```") }.joined(separator: "\n"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                .accessibilityLabel("Quote: \(quote)")
            icon("Remove Quote", "xmark") { withAnimation(.snappy) { session.quote = nil } }.font(.footnote.weight(.semibold))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 20)
        .padding(.trailing, 4)
        .background(theme.onGlass, in: .rect(topLeadingRadius: Corner.box, bottomLeadingRadius: Corner.tail, bottomTrailingRadius: Corner.tail, topTrailingRadius: Corner.box))
        .transition(.opacity)
    }

    private var attachments: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(session.attachments, id: \.self) { part in
                    Group {
                        if let url = part.imageURL { PictureTile(url: url, side: 64, corner: Corner.inside(Corner.box, gap: 14)) } else {
                            VStack(spacing: 6) {
                                Image(systemName: FileChip.symbol(part)).font(.title3)
                                Text(FileChip.name(part)).font(.caption2).lineLimit(1).truncationMode(.middle)
                            }
                            .padding(8)
                            .frame(width: 96, height: 64)
                            .background(theme.onGlass, in: .rect(cornerRadius: Corner.inside(Corner.box, gap: 14)))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        Button("Remove", systemImage: "xmark") { withAnimation(.snappy) { app.detach(part) } }
                            .labelStyle(.iconOnly)
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(.regularMaterial, in: .circle)
                            // Easier to hit than it looks
                            .padding(9)
                            .contentShape(.circle)
                            .buttonStyle(.plain)
                            .offset(x: 15, y: -15)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
        }
    }

    private func send(reply: Bool) {
        guard !isEmpty, !isAsking, !session.isRunning || app.editing != nil else { return }
        guard app.editing == nil, reply else { return post(reply: reply) }
        // The text waits in the box, over which it says that there is no connection
        guard app.connection.isOnline else { return UINotificationFeedbackGenerator().notificationOccurred(.warning) }
        guard let model = engine.model(of: session.chat) else { return picksModel = true }
        guard engine.uptime.wasOffline(model) else { return post(reply: true) }
        isAsking = true
        Task {
            let isOffline = await engine.uptime.ask(model)
            isAsking = false
            // The message stays in the box
            if isOffline { engine.reportOffline(model, session.id) } else if !isEmpty, !session.isRunning { post(reply: true) }
        }
    }

    private func post(reply: Bool) {
        // The text goes up into the chat and becomes a bubble there
        // With a quote its text is not alone in the bubble
        let flies = app.editing == nil && !session.draft.isBlank && session.quote == nil
        if flies, let text = motion.text { motion.stage?.launch(text, color: UIColor(theme.bubble)) }
        if app.editing == nil { motion.stage?.scroll.expects() }
        isFocused = false
        if motion.isExpanded { motion.expand(false) }
        let count = session.chat.nodes.count
        app.send(reply: reply)
        if flies, session.chat.nodes.count > count { motion.flying = session.chat.nodes.last { $0.message.role == .user }?.id }
    }

    private func add(_ parts: [Part]) { withAnimation(.snappy) { session.attachments += parts } }

    /// Pictures and long text become attachments
    private func paste() -> Bool {
        let board = UIPasteboard.general, files = engine.store.files, display = engine.settings.display
        if board.hasImages, !board.hasStrings {
            add((board.images ?? []).compactMap { image in
                image.jpegData(compressionQuality: 0.9).flatMap { try? files.save($0, extension: "jpg") }.map(Part.image)
            })
            return true
        }
        guard display.pastesAsFile, let text = board.string, text.count > display.pasteThreshold, let url = try? files.save(Data(text.utf8), extension: "txt") else { return false }
        add([Part(.document(url: url, name: "pasted_text.txt", mime: "text/plain"))])
        return true
    }
}

/// Shows that the box can be swiped up and down
private struct Handle: View {
    let motion: BoxMotion

    var body: some View {
        ZStack {
            if motion.showsHandle {
                Capsule()
                    .fill(Color(uiColor: .tertiaryLabel))
                    .frame(width: 36, height: 5)
                    .accessibilityElement()
                    .accessibilityLabel(motion.isExpanded ? "Make the text field smaller" : "Make the text field larger")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { motion.expand(!motion.isExpanded) }
                    .transition(.opacity)
            }
        }
        .padding(.top, 6)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: motion.showsHandle)
    }
}

struct FullScreenEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($isFocused)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty { Text(prompt).foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                }
                .padding(.horizontal, 14)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save", systemImage: "checkmark") { dismiss() } } }
                .onAppear { isFocused = true }
        }
    }
}

/// A text field that grows to five lines and can take over pasting
private struct InputBox: UIViewRepresentable {
    let motion: BoxMotion
    @Binding var text: String
    @Binding var isFocused: Bool
    let sendsOnReturn: Bool
    let isPrivate: Bool
    let onPaste: () -> Bool
    let onReturn: () -> Void

    /// A little larger than body text, and still following the text size set in iOS
    static var font: UIFont { UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 18)) }

    final class Box: UITextView {
        var onPaste: () -> Bool = { false }
        #if DEBUG
        /// Writes down who closes the keyboard, for the tests
        override func resignFirstResponder() -> Bool {
            if isFirstResponder {
                let names = Thread.callStackSymbols.dropFirst().prefix(26).map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).joined(separator: " ").prefix(120) }
                Diary.note("closes by\n  " + names.joined(separator: "\n  "))
            }
            return super.resignFirstResponder()
        }

        override func becomeFirstResponder() -> Bool {
            Diary.note("opens")
            let done = super.becomeFirstResponder()
            Diary.note("opened \(done)")
            return done
        }
        #endif
        /// iOS would send it to the other devices of the user as well
        override func copy(_ sender: Any?) {
            guard Clipboard.staysHere(), let range = selectedTextRange, let text = text(in: range), !text.isEmpty else { return super.copy(sender) }
            Clipboard.copy(text)
        }
        override func cut(_ sender: Any?) {
            guard Clipboard.staysHere(), let range = selectedTextRange, let text = text(in: range), !text.isEmpty else { return super.cut(sender) }
            Clipboard.copy(text)
            deleteBackward()
        }
        override func paste(_ sender: Any?) { if !onPaste() { super.paste(sender) } }
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            action == #selector(paste(_:)) && UIPasteboard.general.hasImages || super.canPerformAction(action, withSender: sender)
        }
    }

    func makeCoordinator() -> Writer { Writer(self) }

    func makeUIView(context: Context) -> Box {
        let view = Box()
        motion.text = view
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = Self.font
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 18, left: 15, bottom: 12, right: 15)
        view.showsVerticalScrollIndicator = false
        view.accessibilityLabel = "Message"
        view.accessibilityIdentifier = "message"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: Box, context: Context) {
        context.coordinator.parent = self
        view.onPaste = onPaste
        if view.text != text { view.text = text }
        let key = sendsOnReturn ? UIReturnKeyType.send : .default
        let correction = isPrivate ? UITextAutocorrectionType.no : .default
        if view.returnKeyType != key || view.autocorrectionType != correction {
            view.returnKeyType = key
            view.autocorrectionType = correction
            view.spellCheckingType = isPrivate ? .no : .default
            view.inlinePredictionType = isPrivate ? .no : .default
            view.reloadInputViews()
        }
        // Only when the wish changes. While the keyboard opens, this view can be drawn anew before it knows that the text is being
        // typed in: comparing the two would then close the keyboard again.
        let writer = context.coordinator
        if isFocused != writer.focus {
            #if DEBUG
            Diary.note("focus wanted \(isFocused), is \(view.isFirstResponder)")
            #endif
            writer.focus = isFocused
            let focus = isFocused
            Task {
                #if DEBUG
                // As on an iPhone that is busy
                if !focus, CommandLine.arguments.contains("--late") { try? await Task.sleep(for: .seconds(1.3)) }
                #endif
                guard writer.focus == focus, view.isFirstResponder != focus else { return }
                _ = focus ? view.becomeFirstResponder() : view.resignFirstResponder()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: Box, context: Context) -> CGSize? {
        let width = proposal.width ?? 300
        guard width.isFinite, width > 0 else { return nil }
        // Only a stretched box is told its height
        if let height = proposal.height, height.isFinite, height > 0 { return CGSize(width: width, height: height) }
        let line = view.font?.lineHeight ?? 20, edges = view.textContainerInset.top + view.textContainerInset.bottom
        let wanted = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: min(max(wanted, line + edges), line * 5 + edges).rounded(.up))
    }

    final class Writer: NSObject, UITextViewDelegate {
        var parent: InputBox
        /// What the app wanted the last time
        var focus = false
        init(_ parent: InputBox) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) { parent.text = view.text }
        func textViewDidBeginEditing(_ view: UITextView) { parent.isFocused = true }
        func textViewDidEndEditing(_ view: UITextView) { parent.isFocused = false }

        func textView(_ view: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            // Without anything in it, it does not come up
            parent.motion.isSwiped ? UIMenu(children: []) : nil
        }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n", parent.sendsOnReturn else { return true }
            parent.onReturn()
            return false
        }
    }
}

extension ReasoningLevel {
    var title: String {
        switch self {
        case .off: "Off"
        case .auto: "Auto"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "Extra high"
        case .max: "Max"
        }
    }
}

/// The model that answers, and how hard it thinks. Held, it opens the menu for that.
private struct ModelPill: View {
    @Environment(\.theme) private var theme
    let model: Model?
    @Binding var thinking: ReasoningLevel
    let action: () -> Void

    var body: some View {
        Group {
            if model?.can(.reasoning) == true {
                Menu { ThinkingPicker(level: $thinking).pickerStyle(.inline) } label: { label } primaryAction: { action() }.menuOrder(.fixed)
            } else { Button(action: action) { label } }
        }
        .buttonStyle(Sinking())
        .accessibilityLabel(model.map { "Chat Model: \($0.title)" } ?? "Select Model")
        .accessibilityValue(strength.map { "Thinking: \($0)" } ?? "")
    }

    /// Only when it is not left to the model
    private var strength: String? { model?.can(.reasoning) == true && thinking != .auto ? thinking.title : nil }

    private var label: some View {
        HStack(spacing: 7) {
            if let model { ModelIcon(name: model.slug, size: 20) } else { Image(systemName: "sparkles") }
            Text(model?.title ?? "Select Model").truncationMode(.tail)
            // Not cut off, however long the name is
            if let strength { Text(strength).foregroundStyle(.secondary).fixedSize() }
        }
        .lineLimit(1)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.primary)
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .frame(height: 32)
        .background(theme.onGlass, in: .capsule)
        .padding(.leading, 6)
        .frame(height: 44)
        .contentShape(.rect)
    }
}

/// How hard a model thinks, for a menu
struct ThinkingPicker: View {
    @Binding var level: ReasoningLevel

    var body: some View {
        Picker("Thinking strength", selection: $level) {
            ForEach(ReasoningLevel.allCases, id: \.self) { Text($0.title).tag($0) }
        }
    }
}

/// Says that nobody runs the model of this chat at the moment
private struct OfflineAlert: ViewModifier {
    @Environment(Engine.self) private var engine
    let chatID: ID
    let onChoose: () -> Void

    func body(content: Content) -> some View {
        let failure = engine.failures.last { $0.isOffline && !$0.isReply && $0.chatID == chatID }
        content.alert(failure?.title ?? "", isPresented: Binding { failure != nil } set: { if !$0 { dismiss() } }, presenting: failure) { _ in
            Button("Choose Model", action: onChoose)
            Button("OK", role: .cancel) {}
        } message: { Text($0.message) }
    }

    private func dismiss() { engine.failures.filter { $0.isOffline && !$0.isReply && $0.chatID == chatID }.forEach(engine.dismiss) }
}
