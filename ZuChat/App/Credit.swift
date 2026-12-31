import SwiftUI
import ZuChatCore

/// What is left to spend at OpenRouter, and the warning when that is not much
@MainActor @Observable final class Credit {
    private enum Answer { case left(Double), unavailable }

    private var answer: Answer?
    /// The key that the answer is about
    private var key = ""
    private(set) var warning = CreditWarning()
    /// The chat on screen
    @ObservationIgnored var chat: () -> ID = { "" }
    @ObservationIgnored private var date = Date.distantPast
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private let engine: Engine

    init(_ engine: Engine) { self.engine = engine }

    private var amount: Double? {
        guard key == engine.settings.apiKey, case .left(let amount) = answer else { return nil }
        return amount
    }

    /// Not every key may read the balance
    var isUnavailable: Bool {
        guard key == engine.settings.apiKey, case .unavailable = answer else { return false }
        return true
    }

    /// Such as "$3.98". nil as long as nobody knows.
    var text: String? { amount.map(Self.dollars) }

    /// Nothing can be bought with it any more
    var isEmpty: Bool { amount.map { $0 <= 0 } == true }

    static func dollars(_ amount: Double) -> String { amount.formatted(.currency(code: "USD").presentation(.narrow)) }

    /// At most every two minutes, unless there is a reason to
    func update(now: Bool = false) async {
        let key = engine.settings.apiKey
        if key != self.key { (self.key, answer, date) = (key, nil, .distantPast) }
        guard !key.isBlank, now || date.timeIntervalSinceNow < -120 else { return judge() }
        do {
            let amount = try await engine.client.balance()
            guard key == self.key else { return }
            answer = .left(amount)
        } catch {
            // Without a connection the last answer stays
            guard key == self.key, let error = error as? APIError, [nil, 401, 403].contains(error.status) else { return }
            answer = .unavailable
        }
        date = .now
        judge()
    }

    /// A reply was written. OpenRouter can be late with the bill.
    func spent() {
        asking?.cancel()
        asking = Task {
            for wait in [2, 60] {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled { return }
                await update(now: true)
            }
        }
    }

    /// Whether it is low, also after the settings were changed
    func judge() {
        let settings = engine.settings, isLow = settings.warnsOfLowCredit && amount.map { $0 < settings.lowCredit } == true
        withAnimation(.smooth(duration: 0.3)) { warning.read(isLow: isLow, in: chat()) }
    }

    func opened(_ session: Session, after old: Session) { warning.opened(session.id, isNew: !session.isSaved, after: old.id) }

    func closeWarning() { withAnimation(.smooth(duration: 0.3)) { warning.close() } }
}

/// Over the message box
struct CreditNotice: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    let chatID: ID

    var body: some View {
        if app.credit.warning.chat == chatID, let text = app.credit.text {
            HStack(spacing: 4) {
                Text("\(text) left").foregroundStyle(.secondary).padding(.leading, 16)
                Button("Add Credits") { if let url = URL(string: OpenRouter.creditsPage) { openURL(url) } }
                    .fontWeight(.semibold)
                    .padding(.horizontal, 8)
                    .frame(height: 40)
                    .contentShape(.rect)
                Button("Dismiss", systemImage: "xmark") { app.credit.closeWarning() }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
            }
            .font(.footnote)
            .buttonStyle(.plain)
            .lineLimit(1)
            .glassEffect(.regular, in: .capsule)
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        }
    }
}

/// Under the message box
struct FinePrint: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Text(["AI can make mistakes", app.credit.text.map { "\($0) left" }].compactMap { $0 }.joined(separator: " · "))
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.top, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
