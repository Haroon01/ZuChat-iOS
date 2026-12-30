import SwiftUI
import ZuChatCore

/// The key, and what OpenRouter says about it
struct OpenRouterPage: View {
    @Environment(Engine.self) private var engine
    @State private var showsKey = false
    @State private var asksRemoving = false
    @State private var status = Status.checking
    @State private var balance: String?
    /// The last key that OpenRouter said something about
    @State private var checked: String?
    @State private var isTyped = false

    private enum Status: Equatable { case checking, works, refused(String), unknown(String) }

    var body: some View {
        @Bindable var engine = engine
        let key = engine.settings.apiKey
        Page("OpenRouter") {
            Section {
                HStack(spacing: 12) {
                    Text("API Key").accessibilityHidden(true)
                    Group {
                        if showsKey { TextField("sk-or-…", text: $engine.settings.apiKey, axis: .vertical) } else { SecureField("sk-or-…", text: $engine.settings.apiKey) }
                    }
                    .accessibilityLabel("API Key")
                    .multilineTextAlignment(.trailing)
                    .plainInput()
                    Button(showsKey ? "Hide" : "Show", systemImage: showsKey ? "eye.slash" : "eye") { showsKey.toggle() }.iconInRow()
                }
                if !key.isBlank {
                    LabeledContent("Status") {
                        switch status {
                        case .checking: ProgressView()
                        case .works: answer("Works", symbol: "checkmark.circle.fill").foregroundStyle(.green)
                        case .refused: answer("Not Accepted", symbol: "xmark.circle.fill").foregroundStyle(.red)
                        case .unknown: answer("Not Checked", symbol: "questionmark.circle").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Balance", value: balance ?? "–")
                }
            } footer: {
                switch key.isBlank ? .works : status {
                case .refused(let reason), .unknown(let reason): Text(reason)
                default: Text("All models are used through your account at OpenRouter. The key stays on this iPhone and in the backups you make.")
                }
            }
            Section {
                link("Manage Keys", OpenRouter.keysPage)
                link("Credit", OpenRouter.creditsPage)
            } header: { Text("On openrouter.ai").textCase(nil) }
            if !key.isBlank {
                Section { Button("Remove Key", role: .destructive) { asksRemoving = true } }
            }
        }
        .animation(.smooth, value: key.isBlank)
        .task(id: key) { await check(key) }
        .confirmation("Remove the Key?", isPresented: $asksRemoving, button: "Remove", message: "ZuChat cannot reply without a key. Your chats stay.") {
            showsKey = false
            engine.settings.apiKey = ""
        }
    }

    /// One text, as a row makes room for a label as if it were as narrow as a letter
    private func answer(_ text: String, symbol: String) -> some View {
        Text("\(Image(systemName: symbol)) \(text)").lineLimit(1).accessibilityLabel(text)
    }

    private func link(_ title: String, _ address: String) -> some View {
        URL(string: address).map { url in
            Link(destination: url) {
                HStack {
                    Text(title).foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .tint(.primary)
        }
    }

    /// As soon as the key is entered
    private func check(_ key: String) async {
        defer { isTyped = true }
        // Back from another page, what is known stays
        guard !key.isBlank, checked != key else { return }
        status = .checking
        balance = nil
        // Not for every letter
        if isTyped { try? await Task.sleep(for: .milliseconds(700)) }
        guard !Task.isCancelled else { return }
        do {
            try await engine.client.checkKey()
            status = .works
            checked = key
            balance = try? await Balance.text(engine)
        } catch {
            guard !Task.isCancelled else { return }
            let answered = (error as? APIError).map { $0.status == nil || $0.status == 401 || $0.status == 403 } ?? false
            let reason = (error as? APIError)?.status == 401 ? "OpenRouter does not know this key. Check that all of it was entered." : error.localizedDescription
            status = answered ? .refused(reason) : .unknown("OpenRouter could not be asked: \(error.localizedDescription)")
            checked = answered ? key : nil
        }
    }
}

extension Engine {
    /// Asks about the key in the settings
    var client: Client { Client(settings.apiKey, transport: transport) }
}

/// What is left to spend, asked for at most every two minutes
@MainActor enum Balance {
    private static var known: (key: String, date: Date, text: String)?

    static func text(_ engine: Engine) async throws -> String {
        let key = engine.settings.apiKey
        if let known, known.key == key, known.date.timeIntervalSinceNow > -120 { return known.text }
        let text = try await engine.client.balance().formatted(.currency(code: "USD").presentation(.narrow))
        known = (key, .now, text)
        return text
    }
}

struct BalanceText: View {
    @Environment(Engine.self) private var engine
    @State private var text: String?

    var body: some View {
        Group {
            // Without an answer there is nothing to say; the page of OpenRouter tells why
            if let text { Label(text, systemImage: "creditcard").labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.secondary).lineLimit(1).accessibilityLabel("Balance \(text)") }
        }
        .task(id: engine.settings.apiKey) { text = engine.settings.apiKey.isBlank ? nil : try? await Balance.text(engine) }
    }
}

extension View {
    /// For keys, addresses and names of models
    func plainInput() -> some View { autocorrectionDisabled().textInputAutocapitalization(.never) }
}
