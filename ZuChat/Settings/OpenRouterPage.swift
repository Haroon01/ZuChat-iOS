import SwiftUI
import ZuChatCore

/// The key, and what OpenRouter says about it
struct OpenRouterPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    @State private var showsKey = false
    @State private var asksRemoving = false
    @State private var check = KeyCheck()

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
                        switch check.status {
                        case .checking: ProgressView()
                        case .works: answer("Works", symbol: "checkmark.circle.fill").foregroundStyle(.green)
                        case .refused: answer("Not Accepted", symbol: "xmark.circle.fill").foregroundStyle(.red)
                        case .unknown: answer("Not Checked", symbol: "questionmark.circle").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Balance", value: app.credit.isUnavailable ? "Unavailable" : app.credit.text ?? "–")
                }
            } footer: {
                switch key.isBlank ? .works : check.status {
                case .refused(let reason), .unknown(let reason): Text(reason)
                default: Text("All models are used through your account at OpenRouter. The key stays on this iPhone and in the backups you make.")
                }
            }
            Section {
                SwitchRow("Low Credit Warning", isOn: $engine.settings.warnsOfLowCredit)
                if engine.settings.warnsOfLowCredit {
                    SliderRow(title: "Below", value: $engine.settings.lowCredit, range: 1...20, step: 1, format: { "$\(Int($0))" })
                }
            } footer: {
                Text(app.credit.isUnavailable ? "OpenRouter does not tell the balance to this key, so there can be no warning. It does to a key of the account's owner." : "Shown over the message box while there is less than this left.")
            }
            .disabled(app.credit.isUnavailable)
            Section {
                link("Manage Keys", OpenRouter.keysPage)
                link("Credit", OpenRouter.creditsPage)
            } header: { Text("On openrouter.ai").textCase(nil) }
            if !key.isBlank {
                Section { Button("Remove Key", role: .destructive) { asksRemoving = true } }
            }
        }
        .animation(.smooth, value: key.isBlank)
        .animation(.smooth, value: engine.settings.warnsOfLowCredit)
        .onChange(of: [engine.settings.warnsOfLowCredit ? 1 : 0, engine.settings.lowCredit]) { app.credit.judge() }
        .task(id: key) { await check.run(app) }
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
}

/// Asks OpenRouter about the key as soon as it is entered
@MainActor @Observable final class KeyCheck {
    enum Status: Equatable { case checking, works, refused(String), unknown(String) }
    private(set) var status = Status.checking
    /// The last key that OpenRouter said something about
    @ObservationIgnored private var checked: String?
    @ObservationIgnored private var isTyped = false

    /// Without an answer there is no reason to stop anyone
    var mayWork: Bool {
        switch status {
        case .works, .unknown: true
        case .checking, .refused: false
        }
    }

    func run(_ app: AppModel) async {
        let key = app.engine.settings.apiKey
        defer { isTyped = true }
        // Back from another page, what is known stays
        guard !key.isBlank, checked != key else { return }
        status = .checking
        // Not for every letter
        if isTyped { try? await Task.sleep(for: .milliseconds(700)) }
        guard !Task.isCancelled else { return }
        do {
            try await app.engine.client.checkKey()
            guard !Task.isCancelled else { return }
            await app.credit.update()
            status = .works
            checked = key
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

struct BalanceText: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            // Without an answer there is nothing to say; the page of OpenRouter tells why
            if let text = app.credit.text { Label(text, systemImage: "creditcard").labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.secondary).lineLimit(1).accessibilityLabel("Balance \(text)") }
        }
        .task { await app.credit.update() }
    }
}

extension View {
    /// For keys, addresses and names of models
    func plainInput() -> some View { autocorrectionDisabled().textInputAutocapitalization(.never) }
}
