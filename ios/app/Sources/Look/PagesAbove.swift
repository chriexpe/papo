//! Whatever lies over everything else at this moment. Apple's own pages, and Papo's viewer, are
//! presented from there and not from a row, because rows come and go.

import UIKit

extension UIViewController {
    /// The app's own pages, under everything that was presented.
    private static var pages: UIViewController? {
        UIApplication.shared.connectedScenes
            .lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
    }

    /// How high the screen is that they fill.
    static var pagesHeight: CGFloat { pages?.view.bounds.height ?? 0 }

    /// The app's own pages and all that was presented over them, from the lowest to the highest.
    static var allOverPages: [UIViewController] {
        var all: [UIViewController] = []
        var next = pages
        while let controller = next {
            all.append(controller)
            next = controller.presentedViewController
        }
        return all
    }

    /// Closes everything that was presented over them, for a page that nobody would see otherwise.
    static func closeAllOverPages() { pages?.dismiss(animated: true) }

    /// Whether something was presented over them, also while it comes in or goes away.
    static var coversPages: Bool { pages?.presentedViewController != nil }

    /// Nil while the app has no window, and while something comes in or goes away: UIKit refuses to
    /// present anything then.
    static var onTop: UIViewController? {
        guard var top = pages else { return nil }
        while let above = top.presentedViewController { top = above }
        return top.isBeingPresented || top.isBeingDismissed ? nil : top
    }

    /// Waits until something can be presented, as while the menu goes away in which a link was, and until
    /// what is on top is one that `isRight`. Nil when the task is cancelled first.
    static func freeTop(
        where isRight: (UIViewController) -> Bool = { _ in true }
    ) async -> UIViewController? {
        while !Task.isCancelled {
            if let top = onTop, isRight(top) { return top }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }
}
