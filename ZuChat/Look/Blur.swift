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

/// What scrolls away under the bar gets out of focus and fades. The one of iOS begins only once a new chat was at its very start again.
final class TopBlur: UIView {
    private let blur = BlurView()
    private let shape = Ramp([.black, .black, .clear], at: [0, 0.6, 1])
    private let tint = Ramp([], at: [0, 0.55, 1])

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
        didSet { tint.colors = [color.withAlphaComponent(0.8), color.withAlphaComponent(0.55), color.withAlphaComponent(0)] }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for part in [blur, tint] { part.frame = bounds }
        shape.frame = blur.bounds
    }

    private final class Ramp: UIView {
        override static var layerClass: AnyClass { CAGradientLayer.self }
        var colors: [UIColor] { didSet { paint() } }

        init(_ colors: [UIColor], at places: [Double]) {
            self.colors = colors
            super.init(frame: .zero)
            (layer as? CAGradientLayer)?.locations = places.map { NSNumber(value: $0) }
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in view.paint() }
            paint()
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        private func paint() { (layer as? CAGradientLayer)?.colors = colors.map { $0.resolvedColor(with: traitCollection).cgColor } }
    }
}
