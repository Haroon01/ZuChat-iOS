import SwiftUI
import ZuChatCore

/// The chat and the message box above it.
///
/// UIKit moves them: the box, the chat and what flies between them are layers, which iOS itself moves from one place to the next, also
/// while the app is busy with opening the keyboard. Nothing is laid out again for any of it.
struct ChatStage: UIViewControllerRepresentable {
    @Environment(AppModel.self) private var app
    @Environment(Engine.self) private var engine
    let session: Session
    let motion: BoxMotion

    func makeUIViewController(context: Context) -> StageController {
        let controller = StageController(motion: motion)
        // The end of a long chat is enough to begin with
        controller.scroll.shelf.hidden = max(0, session.chat.nodes.count - 6)
        controller.scroll.chatID = session.id
        controller.farewell = app.farewell.take()
        app.scroll = controller.scroll
        if let place = app.start(of: session), let index = session.chat.nodes.firstIndex(where: { $0.id == place.row }) { controller.scroll.begins(at: place, index) }
        // Set once: both follow the models by themselves
        controller.rows.rootView = AnyView(part(MessageList(session: session, motion: motion, scroll: controller.scroll)))
        controller.box.rootView = AnyView(part(ChatBox(session: session, motion: motion)))
        controller.line.text = { [app] in FinePrint.words(app.credit) }
        controller.words = { [app, engine] text in AnyView(Hosted { SentWords(text: text) }.environment(app).environment(engine)) }
        return controller
    }

    func updateUIViewController(_ controller: StageController, context: Context) {
        controller.isTemporary = session.isTemporary
    }

    private func part(_ content: some View) -> some View { Hosted { content }.environment(app).environment(engine) }
}

final class StageController: UIViewController {
    let rows = UIHostingController(rootView: AnyView(EmptyView()))
    let box = UIHostingController(rootView: AnyView(EmptyView()))
    /// Small print between the box and the edge of the screen
    let line = FinePrint()
    let scroll = ChatScroll()
    private let carrier = Carrier()
    private let label = UILabel()
    private let ghost = GhostView()
    /// Of the temporary chat that was here before
    var farewell: Farewell?
    /// What an empty chat says: the label, and the ghost above it in a temporary one
    private let sign = UIStackView()
    /// The sign lies in it, and fades with it under a tall box
    private let note = UIView()
    /// Shows its content at the same place as the chat does, but above the box
    private let sky = UIView()
    private let motion: BoxMotion
    /// Draws the words of a sent message
    var words: (String) -> AnyView = { _ in AnyView(EmptyView()) }

    init(motion: BoxMotion) {
        self.motion = motion
        super.init(nibName: nil, bundle: nil)
        motion.stage = self
        scroll.motion = motion
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        for host in [rows, box] {
            // Where they lie is up to this controller alone
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            addChild(host)
        }
        scroll.host = rows.view
        scroll.addSubview(rows.view)
        carrier.addSubview(box.view)
        carrier.motion = motion
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .tertiaryLabel
        ghost.cursor = { [weak self] in self?.cursor }
        sign.axis = .vertical
        sign.alignment = .center
        sign.spacing = 12
        for part in [ghost, label] { sign.addArrangedSubview(part) }
        sign.isHidden = true
        name()
        sky.isUserInteractionEnabled = false
        sky.clipsToBounds = false
        note.isUserInteractionEnabled = false
        note.addSubview(sign)
        // The chat fades below it, and only there
        let edge = UIScrollEdgeElementContainerInteraction()
        edge.scrollView = scroll
        edge.edge = .bottom
        line.addInteraction(edge)
        for part in [scroll, note, line, carrier, sky] { view.addSubview(part) }
        for host in [rows, box] { host.didMove(toParent: self) }
        scroll.onScroll = { [weak self] in self?.follow() }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // The bar at the top needs no background of its own
        var page: UIViewController = self
        while let parent = page.parent, !(parent is UINavigationController) { page = parent }
        page.setContentScrollView(scroll, for: .top)
        guard let farewell else { return }
        self.farewell = nil
        farewell.frame = view.bounds
        view.insertSubview(farewell, belowSubview: carrier)
        farewell.begin()
        // Once the ghost is out of its way
        label.alpha = 0
        UIView.animate(withDuration: 0.3, delay: 0.8) { self.label.alpha = 1 }
    }

    /// Of a temporary chat that is being closed. Its page is about to go.
    func leaves() -> Farewell? {
        guard isTemporary, view.window != nil, !GhostView.isStill else { return nil }
        let shots = scroll.shots(above: view.bounds.height - cover - lift, in: view)
        // Where it is, or above the words of the new chat
        let place = shots.isEmpty && !sign.isHidden ? ghost.convert(CGPoint(x: ghost.bounds.midX, y: ghost.bounds.midY), to: view) : CGPoint(x: sign.center.x, y: sign.center.y - 54)
        return Farewell(shots, ghost: place)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds, floor = view.safeAreaInsets.bottom
        if motion.floor != floor { motion.floor = floor }
        // The frame of a moved view must not be set
        if carrier.bounds.size != bounds.size {
            carrier.bounds = CGRect(origin: .zero, size: bounds.size)
            carrier.center = CGPoint(x: bounds.midX, y: bounds.midY)
            box.view.frame = carrier.bounds
            sky.frame = bounds
            note.frame = bounds
        }
        // An iPhone with a home button has no room for it
        line.isHidden = floor < 24
        line.frame = CGRect(x: 0, y: bounds.height - floor - 2, width: bounds.width, height: floor + 2)
        scroll.settle(in: bounds, head: view.safeAreaInsets.top, cover: cover)
        follow()
        placeSign()
    }

    // MARK: The box

    /// How high the box and what lies on it is
    private var height = 104.0
    private var cover: Double { motion.floor + 2 + height }

    func sized(_ new: Double) {
        guard abs(new - height) > 0.5 else { return }
        height = new
        carrier.height = new
        guard viewIfLoaded?.window != nil else { return }
        scroll.covers(cover)
    }

    /// Above a box of the usual height. A larger or stretched one just reaches over it.
    private func placeSign() {
        // Its frame must not be set while it is moved
        sign.bounds.size = sign.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        sign.center = CGPoint(x: view.bounds.midX, y: (view.safeAreaInsets.top + view.bounds.height - motion.floor - 106) / 2)
    }

    /// The tall box lies over it, and would show it as a smudge
    func covers(label isCovered: Bool) {
        guard isCovered != (note.alpha == 0) else { return }
        UIView.animate(withDuration: 0.2) { self.note.alpha = isCovered ? 0 : 1 }
    }

    func shows(empty isEmpty: Bool) {
        guard sign.isHidden == isEmpty else { return }
        defer { ghost.isAwake = isTemporary && !sign.isHidden }
        if isEmpty {
            sign.isHidden = false
            ghost.comes()
        } else if isTemporary, view.window != nil, !GhostView.isStill {
            UIView.animate(withDuration: 0.25) { self.label.alpha = 0 }
            return ghost.shootsUp { [weak self] in
                guard let self else { return }
                sign.isHidden = true
                sign.alpha = 0
                label.alpha = 1
                ghost.isAwake = false
            }
        }
        UIView.animate(withDuration: 0.3) { self.sign.alpha = isEmpty ? 1 : 0 } completion: { _ in self.sign.isHidden = self.sign.alpha == 0 }
    }

    var isTemporary = false {
        didSet {
            guard isTemporary != oldValue, isViewLoaded else { return }
            guard view.window != nil else { return name() }
            UIView.transition(with: note, duration: 0.3, options: .transitionCrossDissolve) { self.name() }
        }
    }

    private func name() {
        label.text = isTemporary ? "Temporary Chat" : "New chat"
        ghost.isHidden = !isTemporary
        ghost.isAwake = isTemporary && !sign.isHidden
        placeSign()
    }

    func typed(_ old: String, _ new: String) { ghost.typed(old, new) }

    /// Where the text cursor is in the window
    private var cursor: CGPoint? {
        guard let text = motion.text, text.isFirstResponder, let end = text.selectedTextRange?.end else { return nil }
        let place = text.caretRect(for: end)
        return place.minX.isFinite && place.minY.isFinite ? text.convert(CGPoint(x: place.midX, y: place.midY), to: nil) : nil
    }

    private var animator: UIViewPropertyAnimator?
    /// Where the box is or is going, above its place
    private(set) var lift = 0.0
    var isGliding: Bool { animator?.isRunning == true }

    /// Where it is on screen at this moment
    var visible: Double {
        guard isGliding, let shown = carrier.layer.presentation() else { return lift }
        return BoxMotion.height(for: -shown.affineTransform().ty)
    }

    /// Under a finger
    func place(_ new: Double) {
        if animator != nil { stop() } else if lift == 0, new != 0 { scroll.leaves(for: BoxMotion.gap(motion.full)) }
        set(new)
    }

    /// Catches it where it is
    func hold() { if isGliding { place(visible) } else { stop() } }

    func glide(to new: Double, _ timing: UITimingCurveProvider) {
        // What was sent is in the chat before it moves, so that it moves only once
        if scroll.waitsForBox { for host in [rows, box] { host.view.layoutIfNeeded() } }
        let now = visible
        UIView.performWithoutAnimation {
            if animator != nil { stop() } else { scroll.leaves(for: BoxMotion.gap(max(new, motion.full))) }
            set(now)
        }
        guard abs(new - now) > 0.1 else {
            set(new)
            return scroll.arrived()
        }
        Smooth.runs(.box, for: 0.8)
        let animator = UIViewPropertyAnimator(duration: 0, timingParameters: timing)
        animator.isInterruptible = true
        animator.addAnimations { self.set(new, glides: true) }
        animator.addCompletion { [weak self] _ in
            guard let self, self.animator === animator else { return }
            self.animator = nil
            scroll.arrived()
        }
        self.animator = animator
        animator.startAnimation()
    }

    private func stop() {
        if let animator, animator.state == .active { animator.stopAnimation(true) }
        animator = nil
    }

    private func set(_ new: Double, glides: Bool = false) {
        lift = new
        let raised = BoxMotion.gap(new)
        carrier.transform = CGAffineTransform(translationX: 0, y: -raised)
        // Stays in the middle of what is left of the page
        sign.transform = CGAffineTransform(translationX: 0, y: -raised / 2)
        line.alpha = 1 - min(raised / 30, 1)
        scroll.ride(raised, glides: glides)
    }

    private func follow() {
        if sky.bounds.origin != scroll.contentOffset { sky.bounds.origin = scroll.contentOffset }
    }

    // MARK: A message on its way into the chat

    private struct Flight {
        let shot: UIView
        /// Where the words begin, and the text field around them, on the page until it lands and then in the chat
        var start: CGPoint
        var field: CGRect
        let text: String
        let color: UIColor
        var isLanding = false
    }
    private var flight: Flight?

    /// Keeps a picture of the text where it was typed, until it is known where its bubble will be
    func launch(_ text: UITextView, color: UIColor) {
        end()
        #if DEBUG
        film()
        #endif
        guard !UIAccessibility.isReduceMotionEnabled, text.window != nil, let shot = text.snapshotView(afterScreenUpdates: false) else { return }
        // Not in the chat yet, which moves for the new message before anything is drawn
        shot.frame = view.convert(text.bounds, from: text)
        view.addSubview(shot)
        let inset = text.textContainerInset, side = text.textContainer.lineFragmentPadding
        let start = CGPoint(x: shot.frame.minX + inset.left + side, y: shot.frame.minY + inset.top - text.contentOffset.y)
        let own = Flight(shot: shot, start: start, field: shot.frame, text: text.text, color: color)
        flight = own
        // Should the message never get a bubble
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            if flight?.shot === own.shot, flight?.isLanding == false { end() }
        }
    }

    /// The bubble of the message lies here in the chat
    func land(on bubble: CGRect) {
        guard var flight, !flight.isLanding, bubble.width > 1 else { return }
        flight.isLanding = true
        let shot = flight.shot
        follow()
        // The chat is on its way down with the keyboard: what counts is where it is on screen now, not where it will be
        CATransaction.flush()
        let shown = (sky.layer.presentation() ?? sky.layer).bounds.origin
        flight.start = CGPoint(x: flight.start.x + shown.x, y: flight.start.y + shown.y)
        flight.field = flight.field.offsetBy(dx: shown.x, dy: shown.y)
        shot.frame = flight.field
        sky.addSubview(shot)
        self.flight = flight
        #if DEBUG
        Diary.note("flies from \(Int(flight.start.y)) to \(Int(bubble.minY)) in the chat, which is at \(Int(shown.y)) and goes to \(Int(sky.bounds.minY))")
        #endif
        let inside = bubble.insetBy(dx: Bubble.side, dy: Bubble.top)
        let shape = CAShapeLayer()
        let from = CGRect(x: flight.field.minX + 8, y: flight.start.y - Bubble.top, width: max(bubble.width, view.bounds.width - 36), height: min(bubble.height, flight.field.height))
        let old = BubbleShape(isSent: true).path(in: from).cgPath, new = BubbleShape(isSent: true).path(in: bubble).cgPath
        let spring = Self.spring
        let grow = CASpringAnimation(keyPath: "path")
        (grow.mass, grow.stiffness, grow.damping) = (spring.mass, spring.stiffness, spring.damping)
        grow.fromValue = old
        grow.toValue = new
        grow.duration = grow.settlingDuration
        let color = CABasicAnimation(keyPath: "fillColor")
        color.fromValue = flight.color.withAlphaComponent(0).cgColor
        color.duration = 0.16
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        (shape.path, shape.fillColor) = (new, flight.color.resolvedColor(with: traitCollection).cgColor)
        sky.layer.insertSublayer(shape, at: 0)
        CATransaction.commit()
        shape.add(grow, forKey: "path")
        shape.add(color, forKey: "color")

        let text = UIHostingController(rootView: words(flight.text))
        text.safeAreaRegions = []
        text.view.backgroundColor = .clear
        text.view.frame = CGRect(origin: flight.start, size: inside.size)
        text.view.alpha = 0
        sky.addSubview(text.view)
        text.view.layoutIfNeeded()
        let way = CGPoint(x: inside.minX - flight.start.x, y: inside.minY - flight.start.y)
        UIView.animate(withDuration: 0.16) {
            text.view.alpha = 1
            shot.alpha = 0
        }
        let move = UIViewPropertyAnimator(duration: 0, timingParameters: UISpringTimingParameters(mass: spring.mass, stiffness: spring.stiffness, damping: spring.damping, initialVelocity: .zero))
        move.addAnimations {
            text.view.center.x += way.x
            text.view.center.y += way.y
            shot.center.x += way.x
            shot.center.y += way.y
        }
        move.addCompletion { [weak self] _ in if self?.flight?.shot === shot { self?.end() } }
        Smooth.runs(.message, for: 0.9)
        move.startAnimation()
    }

    #if DEBUG
    private var frames: [String] = []
    private var filming: Task<Void, Never>?
    private let camera = FrameClock("camera")

    /// Writes down for the tests what is on screen in each frame after a message was sent: the time, the top of the last message
    /// of the user, the top of the text field, where the chat is, and where it is going
    private func film() {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        let begin = CACurrentMediaTime()
        frames = []
        camera.start { [weak self] _ in
            guard let self, let shown = scroll.layer.presentation(), let box = carrier.layer.presentation() else { return }
            let y = shown.bounds.origin.y, top = view.bounds.height - cover + box.affineTransform().ty
            frames.append("\(Int((CACurrentMediaTime() - begin) * 1000)) \(Int((scroll.sentTop ?? 9999) - y)) \(Int(top)) \(Int(y)) \(Int(scroll.contentOffset.y))")
        }
        filming?.cancel()
        filming = Task {
            // Longer where a finger comes into it, which takes its time on a slow Mac
            try? await Task.sleep(for: .seconds(CommandLine.arguments.contains("--long-film") ? 15 : 6))
            guard !Task.isCancelled else { return }
            camera.stop()
            try? frames.joined(separator: "\n").write(toFile: folder + "/sent.txt", atomically: true, encoding: .utf8)
        }
    }
    #endif

    #if DEBUG
    private var watched: [String] = []
    private var watching: Task<Void, Never>?

    /// For the tests: in each frame from when a finger takes the box until it is at rest again, the room the chat leaves for the box,
    /// where the chat is, and how far the box reaches over it
    func watch(_ on: Bool) {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        watching?.cancel()
        if on {
            watched = []
            return camera.start { [weak self] _ in
                guard let self, let shown = scroll.layer.presentation() else { return }
                watched.append(String(format: "%.1f %.1f %.2f", cover, shown.bounds.origin.y, motion.stretch))
            }
        }
        watching = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            camera.stop()
            try? watched.joined(separator: "\n").write(toFile: folder + "/steady.txt", atomically: true, encoding: .utf8)
        }
    }
    #endif

    private static let spring = (mass: 1.0, stiffness: 190.0, damping: 23.0)

    /// The message itself takes over
    private func end() {
        guard let flight else { return }
        self.flight = nil
        motion.flying = nil
        let parts = sky.subviews + [flight.shot], layers = (sky.layer.sublayers ?? []).filter { $0 is CAShapeLayer }
        if !flight.isLanding { return parts.forEach { $0.removeFromSuperview() } }
        Task {
            // Once it is drawn
            try? await Task.sleep(for: .milliseconds(50))
            parts.forEach { $0.removeFromSuperview() }
            layers.forEach { $0.removeFromSuperlayer() }
        }
    }
}

/// As large as the page, but only the box and its arrow can be touched
private final class Carrier: UIView {
    weak var motion: BoxMotion?
    var height = 104.0

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let motion else { return false }
        let top = bounds.height - motion.floor - 2 - height - motion.stretch * motion.room
        if point.y >= top { return true }
        return motion.showsEnd && point.y > top - 70 && abs(point.x - bounds.midX) < 36
    }
}

/// The text of a sent message as it looks in its bubble
struct SentWords: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        MarkdownView(text: text)
            .environment(\.theme, theme.on(sent: true))
            .foregroundStyle(theme.bubbleText)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Tells the stage where the bubble of a message on its way is, and keeps that unseen until the message has arrived
struct Landing: ViewModifier {
    @Environment(\.motion) private var motion
    let id: ID

    func body(content: Content) -> some View {
        let isFlying = motion?.flying == id
        content
            .opacity(isFlying ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { isFlying ? $0.frame(in: .named(RowStack.space)) : .zero } action: { place in
                // Once the chat is laid out
                if place.width > 1 { Task { motion?.stage?.land(on: place) } }
            }
    }
}

extension EnvironmentValues {
    @Entry var motion: BoxMotion?
    @Entry var chatScroll: ChatScroll?
}
