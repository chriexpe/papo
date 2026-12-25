//! Whatever lies over everything else at this moment. Apple's own pages, and Papo's viewer, are
//! presented from there and not from a row, because rows come and go.

import UIKit

extension UIViewController {
    /// Nil while the app has no window, and while something comes in or goes away: UIKit refuses to
    /// present anything then.
    static var onTop: UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return nil }
        while let above = top.presentedViewController { top = above }
        return top.isBeingPresented || top.isBeingDismissed ? nil : top
    }
}
