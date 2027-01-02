import LocalAuthentication
import SwiftUI
import UniformTypeIdentifiers
import ZuChatCore

/// Keeps private assistants closed until Face ID, Touch ID or the passcode has opened them
@MainActor @Observable final class Lock {
    private let engine: Engine
    private var opened: Set<ID> = []
    /// Was open before the app was left for too long. Its pages stay as they are, under the curtain.
    private(set) var expired: Set<ID> = []
    /// From the question until the app is active again: Face ID takes it aside, and gives its answer a moment before it is back
    private(set) var isAsking = false
    /// Tapped somewhere while it was locked, and what to do once it is open. The curtain comes for it, and Face ID over that.
    private var wanted: (id: ID, action: () -> Void)?
    /// Answered already, but the curtain stays until what changes below it has come to rest
    private var covered: ID?
    /// What the curtain is for, besides what is on screen
    var curtained: ID? { covered ?? wanted?.id }
    /// The curtain came for a tap
    var isWanted: Bool { wanted != nil }
    /// Leaves what is on screen of an assistant that stays locked, and says whether there is somewhere to go
    @ObservationIgnored var onRefused: () -> Bool = { false }
    @ObservationIgnored var phase = ScenePhase.active
    /// Asked once, or it would ask again and again
    @ObservationIgnored private var hasAsked: Set<ID> = []
    @ObservationIgnored private var left: ContinuousClock.Instant?
    /// How long the app can be left before it asks again
    private static var patience: Duration {
        #if DEBUG
        if CommandLine.arguments.contains("--impatient") { return .zero }
        #endif
        return .seconds(300)
    }

    init(_ engine: Engine) { self.engine = engine }

    func isLocked(_ id: ID?) -> Bool { id.map { engine.settings.isPrivate($0) && !opened.contains($0) } ?? false }

    // MARK: Asking

    /// Goes on at once unless the assistant is locked, and not at all when it stays so
    func open(_ id: ID, then action: @escaping () -> Void) {
        guard isLocked(id) else { return action() }
        hasAsked.remove(id)
        wanted = (id, action)
    }

    /// Over the curtain. Afterwards everything below it changes at once, and comes to rest before it goes.
    func open(_ id: ID) async {
        guard isLocked(id), covered == nil else { return }
        hasAsked.insert(id)
        let answer = await question("Open “\(engine.settings.assistant(id).title)”")
        // Asked again once the app is back
        guard answer != .left else { return }
        let isOpen = answer == .yes, action = wanted?.id == id ? wanted?.action : nil
        if !isOpen { hasAsked.remove(id) }
        #if DEBUG
        Demo.step(isOpen ? "opens" : "stays locked")
        #endif
        // Nothing has changed yet where it was tapped
        if !isOpen, action != nil { return wanted = nil }
        covered = id
        wanted = nil
        if isOpen {
            unlock(id)
            action?()
        } else if !onRefused() {
            // It stays, and may not ask by itself again
            hasAsked.insert(id)
            return covered = nil
        }
        try? await Task.sleep(for: .milliseconds(600))
        covered = nil
    }

    /// When something locked comes on screen
    func openOnce(_ id: ID) async { if !hasAsked.contains(id) { await open(id) } }

    /// Also when it is open: for the switch itself
    func ask(_ reason: String) async -> Bool { await question(reason) == .yes }

    private enum Answer { case yes, no, left }

    private func question(_ reason: String) async -> Answer {
        guard !isAsking else { return .left }
        isAsking = true
        defer { isAsking = false }
        let answer = await answer(reason)
        while phase == .inactive { try? await Task.sleep(for: .milliseconds(16)) }
        // Whoever left the app right after that is asked again
        return phase != .active ? .left : answer ? .yes : .no
    }

    private func answer(_ reason: String) async -> Bool {
        #if DEBUG
        Demo.step("asks")
        defer { Demo.step("answers") }
        if let answer = await Demo.face() { return answer }
        #endif
        return await Self.check(reason)
    }

    private nonisolated static func check(_ reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Without a passcode there is nothing to ask for. Turning it off needs the passcode, so whoever did that knew it.
            return error?.code == LAError.passcodeNotSet.rawValue
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    /// Whether iOS has something to ask for
    static var isPossible: Bool {
        #if DEBUG
        if CommandLine.arguments.contains("--demo") { return true }
        #endif
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    func unlock(_ id: ID) {
        opened.insert(id)
        expired.remove(id)
    }

    /// Left without being opened
    func forgetExpired() { expired = [] }

    // MARK: Leaving

    func leave() {
        left = left ?? .now
        hasAsked = []
    }

    func comeBack() {
        guard let left else { return }
        self.left = nil
        guard ContinuousClock.now - left >= Self.patience else { return }
        expired.formUnion(opened)
        opened = []
    }
}

/// Copies text. From a private assistant it does not go to the other devices of the user.
@MainActor enum Clipboard {
    static var staysHere: @MainActor () -> Bool = { false }

    static func copy(_ text: String) { copy([UTType.utf8PlainText.identifier: text]) }

    /// Cells for a spreadsheet, and a table for notes and documents
    static func copy(_ table: Block.Table) {
        let cells = table.tabbed
        copy([UTType.utf8PlainText.identifier: cells, UTType.tabSeparatedText.identifier: Data(cells.utf8), UTType.html.identifier: Data(table.html.utf8)])
        #if DEBUG
        Demo.note("table.txt", cells)
        #endif
    }

    private static func copy(_ item: [String: Any]) {
        UIPasteboard.general.setItems([item], options: staysHere() ? [.localOnly: true] : [:])
        #if DEBUG
        Demo.note("copied.txt", staysHere() ? "here" : "everywhere")
        #endif
    }
}

extension View {
    /// Text can be selected, or copied as a whole where a selection would go to the other devices of the user
    @ViewBuilder func copyable(_ text: String, isPrivate: Bool) -> some View {
        if isPrivate { contextMenu { Button("Copy", systemImage: "doc.on.doc") { Clipboard.copy(text) } } } else { textSelection(.enabled) }
    }
}

// MARK: What is shown

/// The picture of an assistant, with a padlock when it is private
struct AssistantPicture: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let assistant: Assistant
    let size: Double

    var body: some View {
        AvatarView(name: assistant.title, avatar: assistant.avatar, size: size)
            .overlay(alignment: .bottomTrailing) {
                if assistant.isPrivate {
                    Image(systemName: app.lock.isLocked(assistant.id) ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: size * 0.26, weight: .bold))
                        .accessibilityLabel("Private")
                        .frame(width: size * 0.46, height: size * 0.46)
                        .background(theme.page, in: .circle)
                        .offset(x: size * 0.1, y: size * 0.06)
                }
            }
    }
}

/// Lies over everything while a private assistant is on screen that may not be seen: in the app switcher, and until Face ID has opened it
struct Curtain: Equatable {
    /// What has to be opened. nil only covers.
    var locked: ID?
    /// It was tapped, and nothing of it is on screen yet
    var isWanted = false
}

@MainActor @Observable private final class CurtainState {
    var curtain = Curtain()
    /// Goes up each time it comes, as it can be for the same one again
    var times = 0
}

/// A still padlock, with nothing to tap. It looks the same whatever it is for, so that nothing moves between one and the other.
private struct CurtainView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let state: CurtainState

    var body: some View {
        let curtain = state.curtain
        ZStack {
            theme.page.ignoresSafeArea()
            Image(systemName: "lock.fill").font(.system(size: 54, weight: .semibold)).foregroundStyle(.secondary).accessibilityLabel("Locked")
                .accessibilityAddTraits(app.canFallBack ? [] : .isButton)
        }
        .contentShape(.rect)
        // Only where every assistant is private: there is nothing else to show, so another try has to be possible
        .onTapGesture { if let id = curtain.locked, !app.canFallBack { Task { await app.lock.open(id) } } }
        // Not in a task of the view, which would end when Face ID takes the app aside
        .onChange(of: Ask(id: curtain.locked, times: state.times, isActive: app.phase == .active), initial: true) {
            guard let id = curtain.locked, app.phase == .active else { return }
            Task {
                // Once it is there
                if curtain.isWanted { try? await Task.sleep(for: .milliseconds(350)) }
                if app.curtain?.locked == id { await app.lock.openOnce(id) }
            }
        }
    }

    private struct Ask: Equatable { var id: ID?, times: Int, isActive: Bool }
}

/// A window of its own, as sheets lie above everything in the window of the app
@MainActor final class CurtainWindow {
    private var window: UIWindow?
    private var shown: Curtain?
    /// Read by one and the same view from the first moment to the last
    private let state = CurtainState()

    func show(_ curtain: Curtain?, in app: AppModel) {
        guard curtain.map(\.locked) != shown.map(\.locked) else { return }
        #if DEBUG
        Demo.step("curtain " + (curtain.map { $0.locked == nil ? "covers" : "locked" } ?? "goes"))
        #endif
        guard let curtain else {
            shown = nil
            guard let window else { return }
            window.isUserInteractionEnabled = false
            return UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState) { window.alpha = 0 } completion: { [weak self] _ in if self?.shown == nil { window.isHidden = true } }
        }
        guard let window = window ?? make(app) else { return }
        // The cover for the app switcher has to be there at once
        let wasHidden = window.isHidden, comes = curtain.isWanted && shown == nil
        if shown == nil { state.times += 1 }
        shown = curtain
        state.curtain = curtain
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        window.isUserInteractionEnabled = true
        if wasHidden { window.alpha = comes ? 0 : 1 }
        window.isHidden = false
        if comes {
            window.layoutIfNeeded()
            UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState) { window.alpha = 1 }
        } else {
            window.layer.removeAllAnimations()
            window.alpha = 1
        }
    }

    private func make(_ app: AppModel) -> UIWindow? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return nil }
        #if DEBUG
        Demo.step("new view")
        #endif
        let new = UIWindow(windowScene: scene)
        new.windowLevel = .alert + 1
        new.rootViewController = UIHostingController(rootView: ThemeReader { CurtainView(state: state) }.environment(app).environment(app.engine))
        new.rootViewController?.view.backgroundColor = .clear
        // The colours the user chose for the tests, which are set on the views of the app
        #if DEBUG
        if let scheme = Demo.scheme { new.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light }
        #endif
        window = new
        return new
    }
}
