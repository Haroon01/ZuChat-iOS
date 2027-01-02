import SwiftUI
import UIKit.UIGestureRecognizerSubclass
import ZuChatCore

/// The companies with their logos: eight, and all of them once the card is open. Then it scrolls by itself, and the sheet goes on where it ends.
struct CompaniesCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var isCalm
    let companies: [ModelFolder]
    let chosen: String?
    /// How far down the sheet the open card may reach
    let room: Double
    @Binding var isOpen: Bool
    let onChoose: (String) -> Void
    @State private var position = ScrollPosition(edge: .top)
    /// A line of the name
    @ScaledMetric(relativeTo: .caption) private var line = 16.0

    private static let gap = 14.0, top = 16.0, circle = 56.0, bar = 48.0, few = 8

    var body: some View {
        let hasMore = companies.count > Self.few, shown = isOpen ? companies : first
        let columns = size >= .accessibility4 ? 2 : size >= .accessibility1 ? 3 : 4
        let cell = Self.circle + 6 + line, rows = (shown.count + columns - 1) / columns
        let all = Self.top + Double(rows) * (cell + Self.gap) - Self.gap
        // The last row shows its half, which says that there is more. Never fewer than three before it, or opening the card shows hardly anything.
        let full = max(3, ((room - Self.bar - Self.top - cell / 2) / (cell + Self.gap)).rounded(.down))
        let height = isOpen ? min(all + 4, Self.top + full * (cell + Self.gap) + cell / 2) : all + (hasMore ? 12 : Self.top)
        VStack(spacing: 0) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: Self.gap) {
                    ForEach(shown) { company($0).frame(height: cell) }
                }
                .padding(.top, Self.top)
                .padding(.horizontal, 8)
                .padding(.bottom, isOpen ? 4 : 0)
                .background { HandsOn() }
            }
            .scrollPosition($position)
            .scrollDisabled(!isOpen)
            .filmed("logos")
            .frame(height: height)
            if hasMore { bar }
        }
        .background(theme.card)
        .clipShape(.rect(cornerRadius: ModelSheet.corner))
    }

    /// The first eight. One from further down that is chosen takes the last place among them.
    private var first: [ModelFolder] {
        let first = companies.prefix(Self.few)
        guard let other = companies.dropFirst(Self.few).first(where: { $0.id == chosen }) else { return Array(first) }
        return first.dropLast() + [other]
    }

    private func company(_ folder: ModelFolder) -> some View {
        let isChosen = folder.id == chosen
        return Button { onChoose(folder.id) } label: {
            VStack(spacing: 6) {
                Group {
                    if folder.isOther { Image(systemName: "ellipsis").font(.system(size: 22, weight: .semibold)).foregroundStyle(.secondary) } else {
                        // Some companies are only known by their models
                        ModelIcon(name: [folder.name, folder.key, folder.items.first?.model.slug ?? ""].first { ModelIcon.icon($0) != nil } ?? folder.name, size: 30)
                    }
                }
                .frame(width: Self.circle, height: Self.circle)
                .background(theme.fill, in: .circle)
                .overlay { if isChosen { Circle().strokeBorder(theme.accent, lineWidth: 2.5).padding(-2.5) } }
                Text(folder.name)
                    .font(.caption.weight(isChosen ? .semibold : .regular))
                    .foregroundStyle(isChosen ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 2)
                    .frame(height: line)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(Sinking())
        .accessibilityLabel(folder.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var bar: some View {
        Button {
            withAnimation(isCalm ? nil : .timingCurve(0.32, 0.72, 0, 1, duration: 0.4)) {
                isOpen.toggle()
                if !isOpen { position.scrollTo(edge: .top) }
            }
        } label: {
            HStack(spacing: 8) {
                Text(isOpen ? "Show fewer" : "Show all").contentTransition(.identity)
                Image(systemName: "chevron.down").font(.footnote.weight(.bold)).rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .font(.subheadline)
            .foregroundStyle(theme.accent)
            .frame(maxWidth: .infinity, minHeight: Self.bar)
            .contentShape(.rect)
        }
        .buttonStyle(Bare())
        .accessibilityLabel(isOpen ? "Show fewer" : "Show all")
        .overlay(alignment: .top) { ModelLine(inset: 0) }
    }
}

/// Gives the finger on to the scroll view around it at the ends, and still bounces there after a flick.
/// An experiment: three ways to do that.
private struct HandsOn: UIViewRepresentable {
    /// Says when a finger comes down, before anything moves
    final class Touch: UIGestureRecognizer {
        var onDown: () -> Void = {}
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            onDown()
            state = .failed
        }
    }

    final class Finder: UIView {
        private static let way = ["--hand-off", "--hand-touch", "--hand-own"].first { CommandLine.arguments.contains($0) } ?? "--hand-began"
        private weak var scroll: UIScrollView?
        private weak var outer: UIScrollView?
        private let touch = Touch()
        private let clock = FrameClock("sheet")
        private var start = 0.0, outerStart = 0.0, isBeyond = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            find()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            find()
        }

        private func around(_ view: UIView) -> UIScrollView? {
            var view = view.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            return view as? UIScrollView
        }

        func find() {
            guard let found = around(self), found !== scroll else { return }
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(moved))
            found.panGestureRecognizer.addTarget(self, action: #selector(moved))
            scroll = found
            outer = around(found)
            say("found \(Self.way) \(type(of: found)) in \(outer.map { "\(type(of: $0))" } ?? "nothing")")
            outer?.panGestureRecognizer.addTarget(self, action: #selector(outerMoved))
            if Self.way == "--hand-off" { found.bounces = false }
            if Self.way == "--hand-touch" {
                touch.onDown = { [weak self] in self?.hold() }
                found.addGestureRecognizer(touch)
            }
        }

        private func say(_ text: String) {
            #if DEBUG
            if CommandLine.arguments.contains("--many-models") { Demo.step(text, in: "logos.txt") }
            #endif
        }

        private func range(_ view: UIScrollView) -> ClosedRange<Double> {
            let top = -view.adjustedContentInset.top
            return top...max(top, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
        }

        private func limit(_ place: Double, _ range: ClosedRange<Double>) -> Double { min(max(place, range.lowerBound), range.upperBound) }

        /// No stretching while a finger moves it. What was stretched goes back by itself.
        private func hold() {
            guard let scroll else { return }
            clock.stop()
            let place = limit(scroll.contentOffset.y, range(scroll))
            say("down at \(scroll.contentOffset.y.rounded())")
            scroll.bounces = false
            if place != scroll.contentOffset.y { UIView.animate(springDuration: 0.35, bounce: 0, options: .allowUserInteraction) { scroll.contentOffset.y = place } }
        }

        @objc private func outerMoved(_ finger: UIPanGestureRecognizer) {
            if finger.state == .began { clock.stop() }
            if finger.state != .changed { say("outer finger \(finger.state.rawValue) at \((outer?.contentOffset.y ?? 0).rounded())") }
        }

        @objc private func moved(_ finger: UIPanGestureRecognizer) {
            guard let scroll else { return }
            if finger.state != .changed {
                say("finger \(finger.state.rawValue) moved \(finger.translation(in: nil).y.rounded()) at \(scroll.contentOffset.y.rounded()), outer \((outer?.contentOffset.y ?? 0).rounded()), bounces \(scroll.bounces)")
            }
            switch Self.way {
            case "--hand-off": break
            case "--hand-touch": if [.ended, .cancelled, .failed].contains(finger.state) { scroll.bounces = true }
            case "--hand-own": own(finger, scroll)
            default:
                if finger.state == .began { hold() }
                if [.ended, .cancelled, .failed].contains(finger.state) { scroll.bounces = true }
            }
        }

        private func own(_ finger: UIPanGestureRecognizer, _ scroll: UIScrollView) {
            guard let outer else { return }
            switch finger.state {
            case .began:
                hold()
                start = limit(scroll.contentOffset.y, range(scroll)) + finger.translation(in: nil).y
                outerStart = outer.contentOffset.y
                isBeyond = false
            case .changed:
                let wanted = start - finger.translation(in: nil).y, place = limit(wanted, range(scroll)), rest = wanted - place
                isBeyond = isBeyond || rest != 0
                guard isBeyond else { return }
                scroll.contentOffset.y = place
                outer.contentOffset.y = limit(outerStart + rest, range(outer))
            case .ended, .cancelled, .failed:
                let wanted = start - finger.translation(in: nil).y
                if isBeyond, wanted != limit(wanted, range(scroll)) { coast(outer, -finger.velocity(in: nil).y) } else { scroll.bounces = true }
            default: break
            }
        }

        /// Goes on as iOS does after a finger, and bounces at the end
        private func coast(_ outer: UIScrollView, _ speed: Double) {
            guard abs(speed) > 50 else { return }
            let range = range(outer)
            var speed = speed, place = outer.contentOffset.y, edge: Double?, time = 0.0
            clock.start { [weak self, weak outer] passed in
                guard let self, let outer else { return }
                if let edge {
                    time += passed
                    outer.contentOffset.y = edge + speed * time * exp(-12 * time)
                    if time > 0.8 { self.clock.stop() }
                } else {
                    place += speed * 0.5 * (1 - exp(-2 * passed))
                    speed *= exp(-2 * passed)
                    if range.contains(place) { outer.contentOffset.y = place } else { edge = self.limit(place, range) }
                    if abs(speed) < 8 { self.clock.stop() }
                }
            }
        }
    }

    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Finder, context: Context) { view.find() }
}
