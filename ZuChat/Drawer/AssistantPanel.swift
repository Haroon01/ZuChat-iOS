import SwiftUI
import ZuChatCore

/// The assistants to choose from, on the glass that the assistant button grows into
struct AssistantPanel: View {
    @Environment(Engine.self) private var engine
    @Environment(\.theme) private var theme
    let selected: ID
    let onSelect: (ID) -> Void
    let onEdit: (ID) -> Void
    @State private var tags: Set<ID> = []
    @State private var height = 200.0

    var body: some View {
        VStack(spacing: 8) {
            Capsule().fill(.tertiary).frame(width: 36, height: 5).padding(.top, 8).accessibilityHidden(true)
            Text("Assistants").font(.headline).accessibilityAddTraits(.isHeader)
            if !engine.settings.tags.isEmpty { TagFilter(tags: $tags).padding(.horizontal, 12) }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(engine.settings.assistants.filter { tags.isEmpty || !tags.isDisjoint(with: $0.tags) }) { row($0) }
                }
                .padding(.horizontal, Corner.boxGap)
                .padding(.bottom, Corner.boxGap)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            }
            .frame(height: min(height, 380))
        }
        .frame(maxWidth: .infinity)
        .clipShape(.rect(cornerRadius: Corner.box))
    }

    private func row(_ assistant: Assistant) -> some View {
        HStack(spacing: 0) {
            Button { onSelect(assistant.id) } label: {
                HStack(spacing: 12) {
                    AvatarView(name: assistant.title, avatar: assistant.avatar, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(assistant.title).font(.body.weight(.medium)).lineLimit(1)
                        if assistant.id == selected { Text("Current Assistant").font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 10)
                .frame(height: 54)
                .contentShape(.rect)
            }
            Button("Edit \(assistant.title)", systemImage: "square.and.pencil") { onEdit(assistant.id) }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .frame(width: 48, height: 54)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(assistant.id == selected ? AnyShapeStyle(theme.bubble.opacity(0.7)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: Corner.inside(Corner.box, gap: Corner.boxGap)))
        .accessibilityAddTraits(assistant.id == selected ? .isSelected : [])
    }
}

/// Follows a finger downwards, from the first moment and also on a list that is at its start
struct PullDown: UIGestureRecognizerRepresentable {
    let onChange: (Double) -> Void
    let onEnd: (_ way: Double, _ speed: Double) -> Void

    init(onChange: @escaping (Double) -> Void, onEnd: @escaping (_ way: Double, _ speed: Double) -> Void) {
        self.onChange = onChange
        self.onEnd = onEnd
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        // Measured on the window, as the view itself moves
        let way = max(0, pan.translation(in: pan.view?.window).y)
        switch pan.state {
        case .began: pan.setTranslation(.zero, in: pan.view?.window)
        case .changed: onChange(way)
        case .ended: onEnd(way, pan.velocity(in: pan.view?.window).y)
        case .cancelled, .failed: onEnd(0, 0)
        default: break
        }
    }

    final class Judge: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
            let speed = pan.velocity(in: window)
            guard speed.y > abs(speed.x) else { return false }
            var view = window.hitTest(pan.location(in: window), with: nil)
            while let current = view {
                if let scroll = current as? UIScrollView, scroll.contentOffset.y > -scroll.adjustedContentInset.top + 1 { return false }
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
