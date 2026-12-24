//! Keeps Apple's swipe back in a navigation stack whose bar is hidden. UIKit's own delegate refuses
//! the swipe then, so this takes its place for both ways to swipe: from the edge and, from iOS 26,
//! from anywhere.

import SwiftUI

/// Goes behind the first screen of the stack, which lives as long as the stack does.
struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
            navigationController?.interactiveContentPopGestureRecognizer?.delegate = self
        }

        /// A swipe on the first screen, or during another transition, would freeze the stack.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let navigationController else { return false }
            return navigationController.viewControllers.count > 1
                && navigationController.transitionCoordinator == nil
        }
    }
}
