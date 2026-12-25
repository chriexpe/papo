//! A finger that taps or moves along a view in a row, told as its share of the width. SwiftUI's own
//! gestures would keep the list under it from scrolling.

import SwiftUI

struct ShareSlider: UIViewRepresentable {
    /// Hears where the finger is, from 0 to 1, and with `isLast` that it let go there. Without a share
    /// iOS took the finger away for something else.
    let moved: (_ share: Double?, _ isLast: Bool) -> Void

    func makeUIView(context: Context) -> Track { Track() }

    func updateUIView(_ track: Track, context: Context) { track.moved = moved }

    final class Track: UIView, UIGestureRecognizerDelegate {
        fileprivate var moved: (Double?, Bool) -> Void = { _, _ in }
        private let pan = UIPanGestureRecognizer()

        init() {
            super.init(frame: .zero)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            pan.addTarget(self, action: #selector(panned))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            for recognizer in [tap, pan] { addGestureRecognizer(recognizer) }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not made from a nib") }

        /// Up and down scrolls the list.
        override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard recognizer === pan else { return super.gestureRecognizerShouldBegin(recognizer) }
            let speed = pan.velocity(in: self)
            return abs(speed.x) > abs(speed.y)
        }

        /// Along the view, no other swipe comes first: not the one that goes back, nor one of the row.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            recognizer === pan && other is UIPanGestureRecognizer
        }

        @objc private func tapped(_ tap: UITapGestureRecognizer) { moved(share(of: tap), true) }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            switch pan.state {
            case .began, .changed: moved(share(of: pan), false)
            case .ended: moved(share(of: pan), true)
            case .cancelled, .failed: moved(nil, true)
            default: break
            }
        }

        private func share(of finger: UIGestureRecognizer) -> Double {
            guard bounds.width > 0 else { return 0 }
            return min(max(finger.location(in: self).x / bounds.width, 0), 1)
        }
    }
}
