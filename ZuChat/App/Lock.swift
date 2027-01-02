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
    /// Its padlock snaps open now
    private(set) var opening: ID?
    /// From the question until the app is active again: Face ID takes it aside, and gives its answer a moment before it is back
    private(set) var isAsking = false
    /// Tapped somewhere while it was locked, and what to do once it is open. The curtain comes for it, and Face ID over that.
    private var wanted: (id: ID, action: () -> Void)?
    /// Open already, but the curtain stays until its padlock is seen to be open, and hides what changes below it
    private var covered: ID?
    /// What the curtain is for, besides what is on screen
    var curtained: ID? { covered ?? wanted?.id }
    /// The curtain came for a tap, and can go again
    var isWanted: Bool { wanted != nil }
    @ObservationIgnored var phase = ScenePhase.active
    /// Asked once by itself. After that a button does, or it would ask again and again.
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
    func isOpen(_ id: ID) -> Bool { opening == id || !isLocked(id) }

    // MARK: Asking

    /// Goes on at once unless the assistant is locked, and not at all when it stays so
    func open(_ id: ID, then action: @escaping () -> Void) {
        guard isLocked(id) else { return action() }
        hasAsked.remove(id)
        wanted = (id, action)
    }

    func giveUp() { wanted = nil }

    /// On the curtain, or on a page that has a padlock of its own
    func open(_ id: ID, onPage: Bool = false) async {
        guard isLocked(id) else { return }
        hasAsked.insert(id)
        guard await ask("Open “\(engine.settings.assistant(id).title)”") else { return }
        opening = id
        #if DEBUG
        Demo.step("opens")
        #endif
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        if onPage {
            // The padlock is seen to open first
            try? await Task.sleep(for: .milliseconds(420))
            return withAnimation(.smooth(duration: 0.25)) {
                unlock(id)
                opening = nil
            }
        }
        // Under the curtain everything changes at once, and has the time until the padlock is open to come to rest
        covered = id
        unlock(id)
        let isWanted = wanted?.id == id
        if isWanted { wanted?.action() }
        try? await Task.sleep(for: .milliseconds(isWanted ? 600 : 420))
        if isWanted { wanted = nil }
        (opening, covered) = (nil, nil)
    }

    /// When something locked comes on screen
    func openOnce(_ id: ID, onPage: Bool = false) async { if !hasAsked.contains(id) { await open(id, onPage: onPage) } }

    /// Also when it is open: for the switch itself
    func ask(_ reason: String) async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        let answer = await answer(reason)
        while phase == .inactive { try? await Task.sleep(for: .milliseconds(16)) }
        // Whoever left the app right after that is asked again
        return answer && phase == .active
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
                    Padlock(isOpen: app.lock.isOpen(assistant.id))
                        .font(.system(size: size * 0.26, weight: .bold))
                        .frame(width: size * 0.46, height: size * 0.46)
                        .background(theme.page, in: .circle)
                        .offset(x: size * 0.1, y: size * 0.06)
                }
            }
    }
}

/// Snaps open when Face ID is done
struct Padlock: View {
    @Environment(\.accessibilityReduceMotion) private var isStill
    let isOpen: Bool

    var body: some View {
        Image(systemName: isOpen ? "lock.open.fill" : "lock.fill")
            .contentTransition(isStill ? .identity : .symbolEffect(.replace.offUp))
            .animation(isStill ? nil : .spring(duration: 0.3, bounce: 0.5), value: isOpen)
            .accessibilityLabel("Private")
    }
}

/// In place of a page of an assistant that is locked
struct LockedPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let id: ID

    var body: some View {
        LockedView(id: id, onPage: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.page.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                // Once the page is there
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { Task { await app.lock.openOnce(id, onPage: true) } }
            }
    }
}

struct LockedView: View {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let id: ID
    var onPage = false

    var body: some View {
        VStack(spacing: 18) {
            Padlock(isOpen: app.lock.isOpen(id)).font(.system(size: 54, weight: .semibold)).frame(height: 70).accessibilityHidden(true)
            Text(engine.settings.assistant(id).title).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Button("Unlock") { Task { await app.lock.open(id, onPage: onPage) } }
                .font(.body.weight(.semibold))
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(app.lock.isAsking || app.lock.opening != nil)
        }
        .padding(32)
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

private struct CurtainView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let state: CurtainState

    var body: some View {
        let curtain = state.curtain
        ZStack {
            theme.page.ignoresSafeArea()
            if let id = curtain.locked {
                LockedView(id: id)
                Group {
                    if curtain.isWanted { Button("Cancel") { app.lock.giveUp() } } else if app.canLeavePrivate { Button("Use Another Assistant") { app.leavePrivate() } }
                }
                .disabled(app.lock.isAsking)
                .opacity(app.lock.opening == nil ? 1 : 0)
                .padding(.bottom, 24)
                .frame(maxHeight: .infinity, alignment: .bottom)
            } else { Image(systemName: "lock.fill").font(.system(size: 54, weight: .semibold)).foregroundStyle(.secondary).accessibilityHidden(true) }
        }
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
    /// Read by one and the same view from the first moment to the last, as another one would cut off the movement of the padlock
    private let state = CurtainState()

    func show(_ curtain: Curtain?, in app: AppModel) {
        guard curtain != shown else { return }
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
