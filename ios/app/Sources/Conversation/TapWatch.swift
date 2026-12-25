//! Tells when a view is tapped, also where the tap does something by itself, which goes on as if
//! nobody watched.

import UIKit

final class TapWatch: NSObject, UIGestureRecognizerDelegate {
    private let tapped: () -> Void

    /// Lives as long as whoever keeps it.
    init(on view: UIView, tapped: @escaping () -> Void) {
        self.tapped = tapped
        super.init()
        let taps = UITapGestureRecognizer(target: self, action: #selector(tap))
        taps.cancelsTouchesInView = false
        taps.delegate = self
        view.addGestureRecognizer(taps)
    }

    @objc private func tap() { tapped() }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
}
