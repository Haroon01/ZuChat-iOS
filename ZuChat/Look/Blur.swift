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

    /// A new animation, as the one from before may have been dropped or finished by iOS: then the blur would stay, whatever its strength
    func begin() {
        end()
        effect = nil
        guard strength > 0 else { return }
        prepare()
        animator?.fractionComplete = strength
    }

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
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // It does not last without one. Whoever shows it begins again once it is on screen.
        if window == nil { end() }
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
}
