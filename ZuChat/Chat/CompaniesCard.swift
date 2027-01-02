import SwiftUI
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

/// Gives the finger on to the scroll view around it at the ends, and still bounces there after a flick. UIKit only gives it on where nothing can
/// stretch, and a touch during the bounce would hold the logos, so there is no stretching while a finger moves them.
private struct HandsOn: UIViewRepresentable {
    final class Finder: UIView {
        private weak var scroll: UIScrollView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            find()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            find()
        }

        func find() {
            var view = superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            guard let found = view as? UIScrollView, found !== scroll else { return }
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(moved))
            found.panGestureRecognizer.addTarget(self, action: #selector(moved))
            scroll = found
        }

        @objc private func moved(_ finger: UIPanGestureRecognizer) {
            guard let scroll else { return }
            switch finger.state {
            case .began:
                let top = -scroll.adjustedContentInset.top, end = max(top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
                let place = min(max(scroll.contentOffset.y, top), end)
                scroll.bounces = false
                // Touched during the bounce: that goes on by itself, and the finger already moves the sheet
                if place != scroll.contentOffset.y { UIView.animate(springDuration: 0.35, bounce: 0, options: .allowUserInteraction) { scroll.contentOffset.y = place } }
            case .ended, .cancelled, .failed: scroll.bounces = true
            default: break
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
