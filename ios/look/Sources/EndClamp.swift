//! The UIKit way to rest the conversation on its end: the trial's fallback.

import SwiftUI
import UIKit

/// Rests a list on its end through UIKit. Goes behind the list's content, inside the scroll view.
struct EndClamp: UIViewRepresentable {
    let hold: ListHold

    func makeUIView(context: Context) -> Finder {
        let finder = Finder(frame: .zero)
        finder.hold = hold
        finder.isUserInteractionEnabled = false
        return finder
    }

    func updateUIView(_ finder: Finder, context: Context) {}

    final class Finder: UIView {
        var hold: ListHold?
        private weak var list: UIScrollView?
        private var link: CADisplayLink?
        private var lastPast = CGFloat.nan

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate()
            link = nil
            guard window != nil else { return }
            var outer = superview
            while let view = outer, !(view is UIScrollView) { outer = view.superview }
            list = outer as? UIScrollView
            let link = CADisplayLink(target: self, selector: #selector(settle))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func settle() {
            guard let list, let hold, !list.isTracking, !list.isDragging, !list.isDecelerating
            else { return }
            let insets = list.adjustedContentInset
            let end = max(
                -insets.top, list.contentSize.height + insets.bottom - list.bounds.height)
            let past = list.contentOffset.y - end
            if past != lastPast { ListLog.note(list, past: past) }
            lastPast = past
            if hold.isMisplaced(past: past) { list.contentOffset.y = end }
        }
    }
}
