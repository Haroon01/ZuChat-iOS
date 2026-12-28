import SwiftUI

/// Glides the scroll view it lies in to its end for as long as it is active, so that growing text moves up smoothly instead of line by line
struct Follower: UIViewRepresentable {
    let isActive: Bool
    /// Goes up when the end was asked for, which stops a scroll view that is still rolling
    let jumps: Int

    func makeUIView(context: Context) -> Glider {
        let view = Glider()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Glider, context: Context) {
        if view.jumps != jumps {
            view.jumps = jumps
            view.stopRolling()
        }
        view.isActive = isActive
    }
    static func dismantleUIView(_ view: Glider, coordinator: ()) { view.isActive = false }

    final class Glider: UIView {
        private let clock = FrameClock()
        /// Kept here as a scroll view rounds its own to whole pixels
        private var y = 0.0
        #if DEBUG
        private var samples: [Int] = []
        #endif

        var jumps = 0

        func stopRolling() {
            guard let scroll, !scroll.isTracking else { return }
            scroll.setContentOffset(scroll.contentOffset, animated: false)
            y = scroll.contentOffset.y
        }

        var isActive = false {
            didSet {
                guard isActive != oldValue else { return }
                if isActive {
                    y = Double(scroll?.contentOffset.y ?? 0)
                    clock.start { [weak self] in self?.step($0) }
                } else {
                    clock.stop()
                    #if DEBUG
                    if samples.count > 30, let folder = ProcessInfo.processInfo.environment["ZUCHAT_OUT"] {
                        try? samples.map(String.init).joined(separator: " ").write(toFile: folder + "/scroll.txt", atomically: true, encoding: .utf8)
                    }
                    samples = []
                    #endif
                }
            }
        }

        private var scroll: UIScrollView? {
            var view = superview
            while let current = view {
                if let scroll = current as? UIScrollView { return scroll }
                view = current.superview
            }
            return nil
        }

        private func step(_ seconds: Double) {
            guard let scroll, !scroll.isTracking, !scroll.isDecelerating else { return }
            let inset = scroll.adjustedContentInset
            let end = max(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
            if abs(scroll.contentOffset.y - y) > 1.5 { y = scroll.contentOffset.y }
            let gap = end - y
            y = abs(gap) < 0.4 ? end : y + gap * (1 - exp(-seconds * 9))
            if scroll.contentOffset.y != y { scroll.contentOffset.y = y }
            #if DEBUG
            samples.append(Int(y))
            #endif
        }
    }
}
