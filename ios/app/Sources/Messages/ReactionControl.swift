//! Lies over a reaction and answers a touch on it: a tap, or a hold of its own. The hold menu of the
//! message is UIKit's and would open as well over a SwiftUI gesture. This is a view that UIKit can
//! find, so the list asks `answersHold` before it opens the menu.

import SwiftUI

struct ReactionControl: UIViewRepresentable {
    let name: String
    /// What a tap does. Nil where it does nothing.
    let hint: String?
    let isOwn: Bool
    let tap: () -> Void
    let hold: () -> Void
    let press: (_ isPressed: Bool) -> Void

    func makeUIView(context: Context) -> HoldArea { HoldArea() }

    func updateUIView(_ area: HoldArea, context: Context) {
        area.accessibilityLabel = name
        area.accessibilityHint = hint
        area.accessibilityTraits = traits
        area.tap = hint == nil ? nil : tap
        area.hold = hold
        area.press = press
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView: HoldArea, context: Context
    ) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    private var traits: UIAccessibilityTraits {
        let kind: UIAccessibilityTraits = hint == nil ? .staticText : .button
        return isOwn ? [kind, .selected] : kind
    }
}

/// No `UIControl`: a list does not scroll with a finger that came to rest on one of those.
final class HoldArea: UIView {
    fileprivate var tap: (() -> Void)?
    fileprivate var hold: (() -> Void)?
    fileprivate var press: ((Bool) -> Void)?

    fileprivate init() {
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityIdentifier = "reaction"
        // VoiceOver has no hold.
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: String(localized: "View reactions")) {
                [weak self] _ in
                self?.hold?()
                return true
            }
        ]
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        addGestureRecognizer(
            UILongPressGestureRecognizer(target: self, action: #selector(held(_:))))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    @objc private func tapped() { tap?() }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        // As Apple's own hold menu does, whose place this takes.
        UIImpactFeedbackGenerator(style: .medium, view: self).impactOccurred()
        hold?()
    }

    override func accessibilityActivate() -> Bool {
        tap?()
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        press?(true)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        press?(false)
    }

    /// Also when the touch turned out to be a tap, a hold or scrolling.
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        press?(false)
    }
}

extension UIView {
    /// Whether something in here answers a hold at this point by itself.
    func answersHold(at point: CGPoint) -> Bool {
        if self is HoldArea { return bounds.contains(point) }
        return subviews.contains { $0.answersHold(at: convert(point, to: $0)) }
    }
}
