//! Keeps Apple's swipe back in a navigation stack whose bar is hidden. UIKit's own delegate refuses
//! the swipe then, so this takes its place for both ways to swipe: from the edge and, from iOS 26,
//! from anywhere.

import SwiftUI

/// Goes behind every screen of the stack, all with the same `rule`: a stack that opens with a page over
/// its first screen, as from the search, never showed that one.
struct SwipeBack: UIViewControllerRepresentable {
    let rule: SwipeBackRule

    func makeUIViewController(context: Context) -> Controller { Controller(rule: rule) }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private let rule: SwipeBackRule

        init(rule: SwipeBackRule) {
            self.rule = rule
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("made in code only") }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            if let navigationController { rule.apply(to: navigationController) }
        }
    }
}

/// When a swipe goes back. UIKit does not keep it, so the owner of the stack does: with a page that is
/// gone it would be gone too, and nothing would stop a swipe on the first screen.
final class SwipeBackRule: NSObject, UIGestureRecognizerDelegate {
    private weak var stack: UINavigationController?

    fileprivate func apply(to stack: UINavigationController) {
        self.stack = stack
        stack.interactivePopGestureRecognizer?.delegate = self
        stack.interactiveContentPopGestureRecognizer?.delegate = self
    }

    /// A swipe on the first screen, or during another transition, would freeze the stack.
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let stack else { return false }
        return stack.viewControllers.count > 1 && stack.transitionCoordinator == nil
    }
}
