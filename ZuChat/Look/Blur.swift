import SwiftUI

/// A blur of any strength. iOS has only a few, so this is one of them that is on its way in and stopped there.
final class BlurView: UIVisualEffectView {
    private var animator: UIViewPropertyAnimator?
    /// From 0 to 1
    var strength = 0.0 {
        didSet {
            guard strength != oldValue else { return }
            if animator == nil { prepare() }
            animator?.fractionComplete = strength
        }
    }

    /// Never changes, so that nothing has to stay on its way
    var isStill = false

    /// It stays as it is now. For iOS an animation would otherwise be on its way for as long as the blur can be seen.
    func rest() {
        guard let animator else { return }
        animator.stopAnimation(false)
        animator.finishAnimation(at: .current)
        self.animator = nil
        if strength == 0 { effect = nil }
    }

    init() {
        super.init(effect: nil)
        isUserInteractionEnabled = false
        // iOS ends whatever is on its way when the app is left
        NotificationCenter.default.addObserver(self, selector: #selector(renew), name: UIApplication.willEnterForegroundNotification, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in view.renew() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Nor does it last without a window
        if window != nil { renew() } else { end() }
    }

    isolated deinit { end() }

    private func end() {
        // An animator that is stopped halfway must not be left so
        animator?.stopAnimation(true)
        animator = nil
    }

    private func prepare() {
        effect = nil
        let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak self] in self?.effect = UIBlurEffect(style: .regular) }
        animator.pausesOnCompletion = true
        self.animator = animator
    }

    @objc private func renew() {
        end()
        guard strength > 0, window != nil else { return effect = nil }
        prepare()
        animator?.fractionComplete = strength
        if isStill { rest() }
    }
}

/// What scrolls away under the bar is covered down to the end of its buttons, and fades just below them, so that what stands in the bar can be
/// read. The one of iOS begins only once a new chat was at its very start again.
final class TopBlur: UIView {
    private let blur = BlurView()
    private let shape = Ramp([.black, .black, .clear])
    private let tint = Ramp([])

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        blur.isStill = true
        blur.strength = 0.4
        blur.mask = shape
        addSubview(blur)
        addSubview(tint)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var color = UIColor.clear {
        didSet { if color != oldValue { shade() } }
    }
    /// Moving colours behind the chat go on behind the bar
    var isThin = false {
        didSet { if isThin != oldValue { shade() } }
    }
    /// How much of its end it fades over
    var fade = 22.0

    private func shade() {
        let strong = color.withAlphaComponent(isThin ? 0.75 : 0.94)
        tint.colors = [strong, strong, color.withAlphaComponent(0)]
    }

    /// Something is this far under the bar. It comes with it, as all of it at once would be seen.
    func covers(_ distance: Double) {
        if isHidden == (distance > 0) { isHidden.toggle() }
        let new = min(1, max(0, distance / fade))
        if tint.alpha != new { tint.alpha = new }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for part in [blur, tint] { part.frame = bounds }
        shape.frame = blur.bounds
        let end = bounds.height > 0 ? max(0, 1 - fade / bounds.height) : 0
        for part in [shape, tint] { part.places = [0, end, 1] }
    }

    private final class Ramp: UIView {
        override static var layerClass: AnyClass { CAGradientLayer.self }
        var colors: [UIColor] { didSet { paint() } }
        var places: [Double] = [] {
            didSet { if places != oldValue { (layer as? CAGradientLayer)?.locations = places.map { NSNumber(value: $0) } } }
        }

        init(_ colors: [UIColor]) {
            self.colors = colors
            super.init(frame: .zero)
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in view.paint() }
            paint()
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        private func paint() { (layer as? CAGradientLayer)?.colors = colors.map { $0.resolvedColor(with: traitCollection).cgColor } }
    }
}
