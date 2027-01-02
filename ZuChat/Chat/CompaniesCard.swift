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
                        ModelIcon(name: [folder.familiar, folder.key, folder.items.first?.model.slug ?? ""].first { ModelIcon.icon($0) != nil } ?? folder.name, size: 30)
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

/// Gives the finger on to the sheet where the logos end, in the same movement, and still lets them bounce after a flick. iOS does neither
/// half: a finger that began on the logos stays with them until it is lifted, and a touch during the bounce holds them.
private struct HandsOn: UIViewRepresentable {
    /// Says when a finger comes down, before it is known what it wants
    private final class Touch: UIGestureRecognizer {
        var onDown: () -> Void = {}

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            onDown()
            state = .failed
        }
    }

    final class Finder: UIView {
        private weak var logos: UIScrollView?
        private weak var sheet: UIScrollView?
        private let touch = Touch()
        private let clock = FrameClock("sheet")
        /// Where the logos would be without an end, when the finger had not moved yet, and where the sheet was
        private var start = 0.0, sheetStart = 0.0
        /// The finger was beyond the end once
        private var isBeyond = false
        private var lastMove = 0.0

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { clock.stop() } else { find() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            find()
        }

        private static func around(_ view: UIView) -> UIScrollView? {
            var view = view.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            return view as? UIScrollView
        }

        func find() {
            guard let found = Self.around(self), let outer = Self.around(found), found !== logos || outer !== sheet else { return }
            logos?.panGestureRecognizer.removeTarget(self, action: #selector(moved))
            found.panGestureRecognizer.addTarget(self, action: #selector(moved))
            touch.onDown = { [weak self] in self?.clock.stop() }
            touch.view?.removeGestureRecognizer(touch)
            outer.addGestureRecognizer(touch)
            (logos, sheet) = (found, outer)
        }

        @objc private func moved(_ finger: UIPanGestureRecognizer) {
            guard let logos, let sheet else { return }
            let way = finger.translation(in: nil).y
            switch finger.state {
            case .began:
                let place = logos.limited(logos.contentOffset.y)
                // No stretching under a finger. Touched during the bounce, that goes on by itself.
                logos.bounces = false
                if place != logos.contentOffset.y { UIView.animate(springDuration: 0.35, bounce: 0, options: .allowUserInteraction) { logos.contentOffset.y = place } }
                (start, sheetStart, isBeyond, lastMove) = (place + way, sheet.contentOffset.y, false, CACurrentMediaTime())
            case .changed:
                lastMove = CACurrentMediaTime()
                let place = logos.limited(start - way), rest = start - way - place
                isBeyond = isBeyond || rest != 0
                guard isBeyond else { return }
                logos.contentOffset.y = place
                sheet.contentOffset.y = sheet.limited(sheetStart + rest)
            case .ended, .cancelled, .failed:
                guard isBeyond, start - way != logos.limited(start - way) else { return logos.bounces = true }
                // A finger that rested before it was lifted still has the speed of its last movement
                if finger.state == .ended, CACurrentMediaTime() - lastMove < 0.08 { coast(-finger.velocity(in: nil).y) }
            default: break
            }
        }

        /// Goes on after the finger as iOS does, and bounces at the end of the sheet
        private func coast(_ first: Double) {
            guard let sheet, abs(first) > 50 else { return }
            var speed = first, place = sheet.contentOffset.y, end: Double?, time = 0.0
            clock.start { [weak self, weak sheet] passed in
                guard let self, let sheet else { return }
                if let end {
                    time += passed
                    sheet.contentOffset.y = time < 0.8 ? end + speed * time * exp(-12 * time) : end
                    if time >= 0.8 { clock.stop() }
                    return
                }
                let left = exp(-2 * passed)
                place += speed * (1 - left) / 2
                speed *= left
                sheet.contentOffset.y = sheet.limited(place)
                if sheet.limited(place) != place { end = sheet.limited(place) } else if abs(speed) < 8 { clock.stop() }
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

private extension UIScrollView {
    /// The nearest place where nothing is stretched
    func limited(_ place: Double) -> Double {
        let top = -adjustedContentInset.top
        return min(max(place, top), max(top, contentSize.height + adjustedContentInset.bottom - bounds.height))
    }
}
