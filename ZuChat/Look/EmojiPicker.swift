import SwiftUI
import ZuChatCore

/// Chooses the emoji of a picture on the emoji keyboard of iOS, which has all of them, their skin tones and a search
struct EmojiPicker: View {
    @Environment(\.dismiss) private var dismiss
    let name: String
    let save: (String) -> Void
    @State private var chosen: Avatar
    @State private var hasKeyboard = true

    init(name: String, avatar: Avatar, save: @escaping (String) -> Void) {
        self.name = name
        self.save = save
        _chosen = State(initialValue: avatar)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                AvatarView(name: name, avatar: chosen, size: 160)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Emoji")
                    .accessibilityValue(emoji ?? "None")
                if !hasKeyboard {
                    Text("Add the Emoji keyboard in Settings, General, Keyboard").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { EmojiKeys(hasKeyboard: $hasKeyboard) { chosen = .emoji($0) } }
            // It may just have been added in the settings
            .onReceive(NotificationCenter.default.publisher(for: UITextInputMode.currentInputModeDidChangeNotification)) { _ in hasKeyboard = EmojiKeys.Keys.keyboard != nil }
            .navigationTitle("Choose Emoji")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        if let emoji { save(emoji) }
                        dismiss()
                    }
                    .disabled(emoji == nil)
                }
            }
        }
    }

    private var emoji: String? { if case .emoji(let emoji) = chosen { emoji } else { nil } }
}

/// Has the keyboard open from the start, without a text field
private struct EmojiKeys: UIViewRepresentable {
    @Binding var hasKeyboard: Bool
    let choose: (String) -> Void

    final class Keys: UIView, UIKeyInput {
        var choose: (String) -> Void = { _ in }
        var hasText: Bool { false }
        override var canBecomeFirstResponder: Bool { true }
        /// The keyboards that are switched on in the settings of iOS. This one is only known by its language.
        static var keyboard: UITextInputMode? { UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } }
        override var textInputMode: UITextInputMode? { Self.keyboard ?? super.textInputMode }
        /// Only a place with a name, even an empty one, has a keyboard of its own
        override var textInputContextIdentifier: String? { "" }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }

        /// Letters from another keyboard are none
        func insertText(_ text: String) { if let emoji = text.last(where: \.isEmoji) { choose(String(emoji)) } }
        func deleteBackward() {}
    }

    func makeUIView(context: Context) -> Keys {
        let view = Keys()
        view.isAccessibilityElement = false
        // Not while the page is being drawn
        Task { hasKeyboard = Keys.keyboard != nil }
        return view
    }

    func updateUIView(_ view: Keys, context: Context) { view.choose = choose }
}
