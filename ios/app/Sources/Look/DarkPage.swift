//! Keeps one page dark that lies over the app, whichever look the app has.
//!
//! SwiftUI's `preferredColorScheme` is for the whole window: the pages below would turn dark before
//! this one has come in to cover them.

import SwiftUI

extension View {
    /// For the outermost view of a page that is presented. In the app's own pages it would turn all of
    /// them dark.
    func darkPage() -> some View {
        background { DarkPage().accessibilityHidden(true) }
    }
}

private struct DarkPage: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        /// Before the page is on the screen, so that nobody sees it light.
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            guard var page = parent else { return }
            while let above = page.parent { page = above }
            page.overrideUserInterfaceStyle = .dark
        }
    }
}
