import SwiftUI
import UIKit.UIGestureRecognizerSubclass
import ZuChatCore

/// Puts the messages below each other, and writes down where each of them is
nonisolated struct RowStack: Layout {
    static let space = "rows"
    /// The room above, below and beside the messages
    static let top = 12.0, bottom = 24.0, side = 16.0
    let places: Places

    /// Only the main thread lays out the chat
    final class Places: @unchecked Sendable {
        struct Row { let id: ID?; let minY, maxY: Double }
        var rows: [Row] = []
        var height = 0.0
    }

    private func heights(_ width: Double, _ subviews: Subviews) -> [Double] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: max(0, width - 2 * Self.side), height: nil)).height }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = Double(proposal.width ?? 360)
        let heights = heights(width, subviews)
        let gaps = Double(max(0, heights.count - 1)) * Bubble.gap
        return CGSize(width: width, height: heights.reduce(0, +) + gaps + Self.top + Self.bottom)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = Self.top, rows: [Places.Row] = []
        for (view, height) in zip(subviews, heights(Double(bounds.width), subviews)) {
            view.place(at: CGPoint(x: bounds.minX + Self.side, y: bounds.minY + y), proposal: ProposedViewSize(width: bounds.width - 2 * Self.side, height: height))
            rows.append(Places.Row(id: view[RowID.self], minY: y, maxY: y + height))
            y += height + Bubble.gap
        }
        places.rows = rows
        places.height = (rows.last?.maxY ?? Self.top) + Self.bottom
    }
}

nonisolated struct RowID: LayoutValueKey { static let defaultValue: ID? = nil }

/// The messages from a long chat that are drawn: its end, and more as soon as that is scrolled up
@MainActor @Observable final class Shelf {
    /// This many messages at the start are not there yet
    var hidden = 0
}

/// The part of the chat on screen when a finger last came down. All in the space of the rows.
@MainActor @Observable final class Grip {
    private var place = (finger: 0.0, top: 0.0, bottom: 0.0)

    func touched(at finger: Double, from top: Double, to bottom: Double) {
        if place != (finger, top, bottom) { place = (finger, top, bottom) }
    }

    /// Which part of a message this tall is lifted for its menu: what is on screen from the top on, and always with the finger on it.
    /// iOS would otherwise shrink the whole message until it fits.
    func part(of frame: CGRect, limit: Double) -> CGRect {
        var top = max(frame.minY, place.top), bottom = min(frame.maxY, place.bottom, top + limit)
        if place.finger > bottom - 30 {
            bottom = min(frame.maxY, place.finger + 60)
            top = max(frame.minY, bottom - limit)
        }
        return CGRect(x: 0, y: top - frame.minY, width: frame.width, height: max(bottom - top, 44))
    }
}

/// Only looks at where a finger comes down
private final class TouchReader: UIGestureRecognizer {
    private let onTouch: (CGPoint) -> Void

    init(_ onTouch: @escaping (CGPoint) -> Void) {
        self.onTouch = onTouch
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { onTouch(touch.location(in: view)) }
        state = .failed
    }
}

/// The scroll view of the chat. It alone decides where the chat is:
/// - what is on screen stays where it is, whatever appears or grows above it
/// - at its end it stays at the end, and glides there while a reply is written
/// - it goes up and down with the message box
/// - a sent message can be kept at the top while its reply grows below it
final class ChatScroll: UIScrollView, UIScrollViewDelegate, UIContextMenuInteractionDelegate {
    let places = RowStack.Places()
    let shelf = Shelf()
    let grip = Grip()
    /// Whose messages these are
    var chatID: ID?
    weak var host: UIView?
    weak var motion: BoxMotion?
    var onScroll: () -> Void = {}
    private let clock = FrameClock()
    private var rows: [RowStack.Places.Row] = []
    private var high = 0.0

    init() {
        super.init(frame: .zero)
        delegate = self
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .interactive
        alwaysBounceVertical = true
        // What stands in the bar has to be readable above any chat. The box is glass, which needs to see the chat as it is.
        topEdgeEffect.style = .hard
        bottomEdgeEffect.style = .soft
        // Until it is at its place
        alpha = 0
        addInteraction(UIContextMenuInteraction(delegate: self))
        addGestureRecognizer(TouchReader { [weak self] finger in
            guard let self else { return }
            touched(at: finger)
            grip.touched(at: finger.y, from: contentOffset.y + head, to: contentOffset.y + bounds.height - cover - raised)
        })
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A swipe that starts on a button scrolls as well
    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// Comes after every movement, also those that iOS tells nobody of
    override func layoutSubviews() {
        super.layoutSubviews()
        onScroll()
    }

    // MARK: Menus of long messages

    /// Told by the messages that are too long to be lifted as a whole
    struct LongMessage {
        var frame: CGRect
        var color: UIColor
        /// How tall the menu will be
        var height: Double
        /// nil while it has none
        var menu: () -> UIMenu?
    }
    var long: [ID: LongMessage] = [:]
    private var lifted: UITargetedPreview?

    /// Whose menu it is, and a picture of the part of it that is lifted. The message itself stays where it is: iOS hides what it lifts,
    /// which would leave a hole in the chat for the rest of a long one.
    private func lift(at place: CGPoint) -> UIMenu? {
        guard let host, let row = rows.first(where: { place.y >= $0.minY && place.y <= $0.maxY }), let id = row.id, let message = long[id],
              message.frame.contains(place), let menu = message.menu() else { return nil }
        let part = grip.part(of: message.frame, limit: room(besides: message.height)).offsetBy(dx: message.frame.minX, dy: message.frame.minY)
        guard let shot = host.resizableSnapshotView(from: part, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
        let look = UIPreviewParameters()
        look.backgroundColor = message.color
        look.visiblePath = UIBezierPath(roundedRect: CGRect(origin: .zero, size: part.size), cornerRadius: Bubble.corner)
        lifted = UITargetedPreview(view: shot, parameters: look, target: UIPreviewTarget(container: host, center: CGPoint(x: part.midX, y: part.midY)))
        return menu
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let menu = lift(at: location) else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in menu })
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? { lifted }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, dismissalPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? { lifted }

    // MARK: Selecting text in a bubble

    private var selection: (row: ID, end: () -> Void)?
    private var finger = CGPoint.zero

    /// The text of this message can be selected now, starting with the paragraph that was held or tapped
    func selects(in row: ID, afterMenu: Bool = true, onQuote: ((String) -> Void)? = nil, onEnd: @escaping () -> Void) {
        endSelection()
        selection = (row, onEnd)
        let place = finger
        Task {
            guard let texts = await texts(afterMenu), selection?.row == row, let host else { return }
            for text in texts {
                text.onEmpty = { [weak self] in self?.endSelection() }
                text.onQuote = onQuote
            }
            let near = nearest(texts, place, host)
            near?.select(at: host.convert(place, to: near))
        }
    }

    /// The paragraph that was held. Its message can be selected for a moment, as only then its text can be asked for.
    func reads(onEnd: @escaping (String?) -> Void) {
        endSelection()
        let place = finger
        Task {
            guard let texts = await texts(true), let host, let near = nearest(texts, place, host) else { return onEnd(nil) }
            onEnd(near.quote(at: host.convert(place, to: near)))
        }
    }

    private func texts(_ afterMenu: Bool) async -> [SelectView]? {
        // The menu puts the bubble back first
        try? await Task.sleep(for: .milliseconds(afterMenu ? 350 : 60))
        return host.map(selectable)
    }

    private func nearest(_ texts: [SelectView], _ place: CGPoint, _ host: UIView) -> SelectView? { texts.min { away($0, place, host) < away($1, place, host) } }

    private func away(_ text: UIView, _ place: CGPoint, _ host: UIView) -> Double {
        let frame = text.convert(text.bounds, to: host)
        return max(frame.minY - place.y, place.y - frame.maxY, 0) + max(frame.minX - place.x, place.x - frame.maxX, 0) / 1000
    }

    private func selectable(_ view: UIView) -> [SelectView] { view.subviews.flatMap { ($0 as? SelectView).map { [$0] } ?? selectable($0) } }

    func endSelection() {
        guard let selection else { return }
        self.selection = nil
        selection.end()
    }

    /// Outside of the bubble it ends. The handles reach over its edge a little.
    private func touched(at place: CGPoint) {
        finger = place
        shown = nil
        guard let selection else { return }
        guard let row = rows.first(where: { $0.id == selection.row }), place.y > row.minY - 24, place.y < row.maxY + 24 else { return endSelection() }
    }

    // MARK: Its limits

    /// The bar above it, the box over its end, and how far that is above its place
    private var head = 0.0, cover = 0.0, raised = 0.0
    /// It can be scrolled this far although the last message ends before: a message is or was kept at the top
    private var reach: Double?

    private var first: Double { -head }
    /// The most that is lifted of a long message, when its menu needs this much room
    func room(besides menu: Double) -> Double { max(150, (bounds.height - head - 34 - menu - 24) / 1.1) }
    /// Where the end of the last message lies on the box
    private var end: Double { max(first, high + cover + raised - bounds.height) }
    private var last: Double { max(end, reach ?? first) }
    private var isMoved: Bool { isTracking || isDragging || isDecelerating }

    /// Tells iOS how far it can be scrolled, which must not move it
    private func limit() {
        let new = UIEdgeInsets(top: head, left: 0, bottom: max(cover + raised, (reach ?? -.infinity) - high + bounds.height), right: 0)
        guard new != contentInset else { return }
        let now = contentOffset
        contentInset = new
        verticalScrollIndicatorInsets = UIEdgeInsets(top: head, left: 0, bottom: cover + raised, right: 0)
        if !isMoved, contentOffset != now { contentOffset = now }
    }

    func settle(in bounds: CGRect, head: Double, cover: Double) {
        guard bounds.width > 0, frame != bounds || head != self.head || cover != self.cover else { return }
        let wasAtEnd = isPlaced && contentOffset.y > end - 3
        frame = bounds
        (self.head, self.cover) = (head, cover)
        if host?.frame.width != bounds.width { host?.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(high, 1)) }
        limit()
        if wasAtEnd { move(to: last) }
        showAgain()
        if places.height > 0 { grew() }
    }

    /// The box got taller or lower
    func covers(_ new: Double) {
        guard new != cover else { return }
        let wasAtEnd = isPlaced && pin == nil && contentOffset.y > end - 3
        cover = new
        limit()
        if wasAtEnd, !isMoved, !waitsForBox, arrives < CACurrentMediaTime() { UIView.animate(withDuration: 0.25) { self.move(to: self.last) } }
        look()
    }

    // MARK: Its rows

    private var isPlaced = false
    private var isLoading = false
    /// The message to show, from a search or from the last time
    private var target: Place?
    /// It was shown and nobody has moved the chat since. Pictures and the bar can still change their height.
    private var shown: Place?

    /// The rows were laid out anew
    func grew() {
        guard bounds.height > 0, places.height > 0 else { return }
        let new = places.rows, now = Double(contentOffset.y), wasAtEnd = now > end - 3
        // The first message on screen stays where it is
        var shift = 0.0
        for row in rows where row.maxY > now + head + 1 {
            guard let id = row.id, let place = new.first(where: { $0.id == id }) else { continue }
            shift = place.minY - row.minY
            break
        }
        (rows, high, isLoading) = (new, places.height, false)
        let size = CGSize(width: bounds.width, height: high)
        if contentSize != size { contentSize = size }
        if host?.frame.size != size { host?.frame = CGRect(origin: .zero, size: size) }
        if let goal = pinGoal { reach = goal } else if let old = reach, shift != 0 { reach = old + shift }
        limit()
        if !isPlaced {
            isPlaced = true
            move(to: last)
            alpha = 1
        } else {
            if contentOffset.y != now + shift, !isMoved || shift != 0 { move(to: now + shift) }
            if !isMoved {
                if wasAtEnd, isAtEnd, pin == nil, !isActive { move(to: last) } else if contentOffset.y > last + 0.5 {
                    UIView.animate(withDuration: 0.35) { self.move(to: self.last) }
                }
            }
        }
        if let target, rows.contains(where: { $0.id == target.row }) {
            (self.target, shown) = (nil, target)
            isAtEnd = false
            (pin, isPinning) = (nil, false)
        }
        showAgain()
        load()
        look()
    }

    private func load() {
        guard isPlaced, !isLoading, shelf.hidden > 0, contentOffset.y + head < bounds.height * 1.5 else { return }
        isLoading = true
        Task { shelf.hidden = max(0, shelf.hidden - 2) }
    }

    /// Shows a message, whose row may not be there yet
    func show(_ id: ID, at index: Int) {
        target = .top(of: id)
        if shelf.hidden > index { shelf.hidden = max(0, index - 1) } else { grew() }
    }

    /// The same before anything is laid out
    func begins(at place: Place, _ index: Int) {
        target = place
        shelf.hidden = min(shelf.hidden, max(0, index - 1))
    }

    private func showAgain() {
        guard isPlaced, !isMoved, raised < 0.5, let shown, let row = rows.first(where: { $0.id == shown.row }) else { return }
        let goal = min(max(first, row.minY - head - shown.offset), last)
        if contentOffset.y != goal { move(to: goal) }
    }

    /// Pictures of the messages on screen, down to this height
    func shots(above bottom: Double, in view: UIView) -> [UIView] {
        guard let host else { return [] }
        let screen = view.convert(CGRect(x: 0, y: 0, width: view.bounds.width, height: max(bottom, 0)), to: host)
        return rows.compactMap { row in
            let part = CGRect(x: 0, y: row.minY, width: host.bounds.width, height: row.maxY - row.minY).intersection(screen)
            guard row.id != nil, part.height > 1, let shot = host.resizableSnapshotView(from: part, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
            shot.frame = view.convert(part, from: host)
            return shot
        }
    }

    var isReady: Bool { isPlaced && target == nil && !rows.isEmpty }

    /// The first message on screen and where it is, with the box in its place. nil at the end of the chat.
    var place: Place? {
        let now: Double = raised > 0.5 ? way?.start ?? Double(contentOffset.y) - raised : Double(contentOffset.y)
        guard now < high + cover - bounds.height - 40, let row = rows.first(where: { $0.id != nil && $0.maxY > now + head + 1 }), let id = row.id else { return nil }
        return Place(row: id, offset: row.minY - now - head)
    }

    // MARK: Where it is

    /// Kept here as iOS rounds its own to whole pixels
    private var y = 0.0

    private func move(to new: Double) {
        // From where it was put last: iOS itself may have moved it since, as the chat got shorter
        if let way { self.way = (way.start + new - y, way.share) }
        y = new
        if contentOffset.y != new { contentOffset.y = new }
    }

    func scrollViewDidScroll(_ view: UIScrollView) {
        onScroll()
        guard isPlaced else { return }
        if isMoved {
            // A little way up is enough to read on in peace
            let isNear = contentOffset.y >= end - 40
            isAtEnd = contentOffset.y < grabbed.y - 6 ? isNear && !isWritten : isNear || grabbed.isAtEnd
            if let old = reach, pin == nil {
                // The space below the last message is gone as soon as it is scrolled away
                let new = min(old, contentOffset.y)
                reach = new > end ? new : nil
                if new != old { limit() }
            }
        } else if contentOffset.y >= end - 40, !isWritten { isAtEnd = true }
        load()
        look()
    }

    func scrollViewWillBeginDragging(_ view: UIScrollView) {
        letGo()
        grabbed = (contentOffset.y, isAtEnd && contentOffset.y >= end - 40)
    }

    /// Where the chat was when a finger took it, and whether it followed its end
    private var grabbed = (y: 0.0, isAtEnd: false)
    /// What is written now comes in below the screen
    var hidesEnd: Bool { isPlaced && !isAtEnd && contentOffset.y + bounds.height - cover - raised < high - RowStack.bottom - 60 }

    func scrollViewWillEndDragging(_ view: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) { isFlicked = abs(velocity.y) > 0.3 }

    func scrollViewShouldScrollToTop(_ view: UIScrollView) -> Bool {
        letGo()
        isAtEnd = false
        return true
    }

    /// A finger has it
    private func letGo() {
        shown = nil
        pin = nil
        isPinning = false
        way = nil
    }

    private func stopRolling() {
        setContentOffset(contentOffset, animated: false)
        y = contentOffset.y
    }

    /// Something in it opens or closes by hand, which goes downwards, away from the finger
    func stay() {
        isAtEnd = false
        isSettling = false
        tick()
        #if DEBUG
        watch()
        #endif
    }

    #if DEBUG
    private let camera = FrameClock()

    /// For the tests: how far anything on screen above the finger moves, in any frame, while something opens or closes below it
    private func watch() {
        guard let host, let window, let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        func place(_ layer: CALayer) -> CGRect { (layer.presentation() ?? layer).convert((layer.presentation() ?? layer).bounds, to: window.layer.presentation() ?? window.layer) }
        func leaves(_ layer: CALayer) -> [CALayer] { layer.sublayers.map { $0.flatMap(leaves) } ?? [layer] }
        let low = convert(finger, to: nil).y
        let seen = leaves(host.layer).map { (layer: $0, was: place($0)) }.filter { $0.was.height > 0 && $0.was.minY > head && $0.was.minY < low }
        var most = 0.0, frames = 0
        camera.start { _ in
            frames += 1
            for (layer, was) in seen where layer.superlayer != nil {
                let now = place(layer)
                // An arrow that turns keeps its middle, and a card that grows its top
                most = max(most, min(abs(now.minY - was.minY), abs(now.midY - was.midY)))
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            camera.stop()
            try? "\(seen.count) \(frames) \(most)".write(toFile: folder + "/stay.txt", atomically: true, encoding: .utf8)
        }
    }
    #endif

    private var isFar = false
    /// Says whether the last message is out of sight
    private func look() {
        let far = rows.count > 0 && !isActive && end - contentOffset.y > 120
        guard far != isFar else { return }
        isFar = far
        Task { if motion?.showsEnd != isFar { motion?.showsEnd = isFar } }
    }

    // MARK: With the message box

    /// Where the chat is while the box is in its place, and how much of the box's way it goes along. Kept until the chat itself is
    /// scrolled, so that it comes back to the same point however often the box goes up and down.
    private var way: (start: Double, share: Double)?
    private var isFlicked = false

    /// The box leaves the place where it rests, and will go up to this height at most
    func leaves(for top: Double) {
        shown = nil
        let now = Double(contentOffset.y)
        if let way, abs(way.start + raised * way.share - now) < 2 { return }
        y = now
        if raised < 0.5 {
            // Free space below the last message is used up by the box alone. Spread over its whole way, the chat never starts or stops with a jolt.
            let free = max(0, now - (high + cover - bounds.height))
            way = (now, rows.isEmpty || top < 1 ? 0 : min(max((top - free) / top, 0), 1))
        } else {
            // With the box, but not past the start or the end of the chat
            let start = min(max(now - raised, first), max(first, high + cover - bounds.height, reach ?? first))
            way = (start, (now - start) / raised)
        }
    }

    /// A message was sent while the box is still up. The chat waits for the box, and then goes to its new end together with it.
    var waitsForBox: Bool { CACurrentMediaTime() < waits }
    private var waits = 0.0
    /// Until when the box is on its way, and the chat with it
    private var arrives = 0.0

    func ride(_ new: Double, glides: Bool = false) {
        guard new != raised else { return }
        if glides { (waits, arrives) = (0, CACurrentMediaTime() + 0.5) }
        if isDecelerating, !isFlicked { stopRolling() }
        if glides, !isMoved, let goal = goal(raised: new) {
            // One way to one place, which is known before anything moves
            raised = new
            limit()
            way = nil
            y = goal
            contentOffset.y = goal
            #if DEBUG
            note()
            #endif
            return
        }
        if !isMoved, way == nil { leaves(for: max(new, BoxMotion.gap(motion?.full ?? 0))) }
        raised = new
        if isMoved {
            // The finger moves it, and the box takes the end of the chat along
            limit()
            if !isTracking, contentOffset.y > last { contentOffset.y = last }
        } else {
            limit()
            if let way {
                y = way.start + new * way.share
                contentOffset.y = y
            }
        }
        #if DEBUG
        note()
        #endif
    }

    func arrived() {
        arrives = 0
        look()
    }

    /// Where the chat belongs with the box at this height: with the sent message at the top, or at its end while something is written.
    /// A message at the top stays there when the box goes down, however late the keyboard closes.
    private func goal(raised height: Double) -> Double? {
        if pin != nil { return isPinning || height < 0.5 ? pinGoal : nil }
        return isWritten && isAtEnd ? max(first, high + cover + height - bounds.height) : nil
    }

    // MARK: While a reply is written

    /// Follows the end of the chat
    private var isAtEnd = true
    private var isRunning = false
    /// Goes on a little longer than the reply is written, as its text comes in later
    private var isSettling = false
    /// The sent message that stays at the top, and whether it is still on its way there
    private var pin: ID?
    private var isPinning = false
    private var settling: Task<Void, Never>?
    /// This much of a long sent message stays in view
    private static let peek = 120.0

    private var isWritten: Bool { isRunning || isSettling }
    private var isActive: Bool { isWritten && isAtEnd && pin == nil }

    private var pinGoal: Double? {
        guard let pin, let row = rows.first(where: { $0.id == pin }) else { return nil }
        return max(first, row.maxY - min(Self.peek, row.maxY - row.minY) - head - 16)
    }

    func runs(_ on: Bool) {
        guard on != isRunning else { return }
        isRunning = on
        settle()
    }

    func sent(_ id: ID, pins: Bool) {
        stopRolling()
        shown = nil
        (pin, isPinning) = (pins ? id : nil, pins)
        // It counted from where the chat was before
        way = nil
        #if DEBUG
        sentRow = id
        #endif
        if !pins { isAtEnd = true }
        settle()
    }

    /// A message is about to come into the chat from the box. The keyboard closes for it, unless it does not within a moment.
    func expects() {
        if raised > 0.5, !isMoved {
            waits = CACurrentMediaTime() + 0.6
            // The message before is no longer the one to keep at the top
            (pin, isPinning) = (nil, false)
        }
        #if DEBUG
        // The message before is not the one that is filmed
        sentRow = nil
        #endif
        settle()
    }

    #if DEBUG
    /// Where the last message of the user begins
    var sentTop: Double? { sentRow.flatMap { id in rows.first { $0.id == id }?.minY } }
    private var sentRow: ID?
    #endif

    /// Goes to the end, also while it still rolls from a flick
    func jump() {
        stopRolling()
        shown = nil
        (pin, isPinning, reach) = (nil, false, nil)
        isAtEnd = true
        settle()
    }

    private func settle() {
        isSettling = true
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            isSettling = false
            tick()
        }
        tick()
    }

    private func tick() {
        if isRunning || isSettling || isPinning { clock.start { [weak self] in self?.step($0) } } else { clock.stop() }
        look()
    }

    private func step(_ seconds: Double) {
        guard isPlaced, !isMoved, !waitsForBox, arrives < CACurrentMediaTime() else { return }
        guard let goal = pin != nil ? (isPinning ? pinGoal : nil) : isAtEnd ? end : nil else { return }
        if abs(contentOffset.y - y) > 1.5 { y = contentOffset.y }
        let gap = goal - y
        if abs(gap) < 0.4 {
            if gap != 0 { move(to: goal) }
            if isPinning {
                isPinning = false
                tick()
            }
        } else { move(to: y + gap * (1 - exp(-seconds * 9))) }
    }

    #if DEBUG
    /// Where the box and the end of the chat were, for the tests
    private var links: [String] = []
    private var writing: Task<Void, Never>?
    private func note() {
        guard let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] else { return }
        links.append("\(Int(raised)) \(Int(end - contentOffset.y))")
        writing?.cancel()
        writing = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            Diary.note("box at \(Int(raised)), chat \(Int(contentOffset.y)) of \(Int(end))")
            try? links.joined(separator: "\n").write(toFile: folder + "/link.txt", atomically: true, encoding: .utf8)
            links = []
        }
    }
    #endif

    // MARK: Haptics

    private let haptics = UIImpactFeedbackGenerator(style: .soft)
    private var pulsed = 0.0

    /// Letters of the reply appeared on screen
    func pulse() {
        let now = CACurrentMediaTime()
        guard now - pulsed > 0.075, window != nil else { return }
        pulsed = now
        haptics.impactOccurred(intensity: 0.4)
    }
}
