//! Keeps a conversation at its newest message while the bars and the keyboard around it change, and
//! is the one that says whether the person has left it.
//!
//! What SwiftUI offers for this goes past the end by the whole bottom inset when that inset changes,
//! and a correction through `ScrollPosition` pulls against the finger (iOS 26 and 27). So the
//! scroll view underneath is watched on every frame, and put right only while nothing else moves it.

import SwiftUI
import UIKit

@Observable final class NewestMessage {
    /// Older messages are being read. The call folds with this. While the list moves it only ever
    /// turns true, or the call would come and go under a finger that rests near the end.
    private(set) var isAway = false

    /// On its way back because the person asked for it.
    @ObservationIgnored private var isReturning = false
    /// On its way to a message that the screen scrolls to.
    @ObservationIgnored private var isGliding = false

    /// About a line of text, in points: that close to the end is at the newest message.
    private static let nearby: CGFloat = 40

    /// The messages on screen only fly past on the way to another one.
    var isPassingBy: Bool { isReturning || isGliding }

    /// Before a scroll to another message, which starts some frames later.
    func leave() {
        isReturning = false
        isGliding = true
    }

    func comeBack() { isReturning = true }

    func changed(to phase: ScrollPhase) { isGliding = phase == .animating }

    /// Once a frame. `share` is how much of its way to the end the list covers in this one.
    fileprivate func watch(_ list: UIScrollView, share: CGFloat) {
        let isHeld = list.isTracking || list.isDragging
        if isHeld { isReturning = false }
        if isReturning, list.isDecelerating || isGliding {
            list.stopScrollingAndZooming()
            isGliding = false
        }

        if isHeld || list.isDecelerating || isGliding {
            if !isAway, list.wayToNewest > Self.nearby { isAway = true }
        } else {
            settle(list, share: share)
        }
    }

    private func settle(_ list: UIScrollView, share: CGFloat) {
        let way = list.wayToNewest
        if isAway, !isReturning {
            guard way <= Self.nearby else { return }
            // The finger brought it back, or the keyboard closed and the end came to the list.
            isAway = false
        }
        if abs(way) > 1 {
            // The last points go at once: a share of them would round to nothing.
            list.contentOffset.y += abs(way) < 4 ? way : way * share
        } else if isReturning {
            isReturning = false
            isAway = false
        }
    }
}

/// Goes behind the rows, inside the scroll view, and finds it from there.
struct NewestMessageKeeper: UIViewRepresentable {
    let newest: NewestMessage

    func makeUIView(context: Context) -> Finder {
        let finder = Finder(newest: newest)
        finder.isUserInteractionEnabled = false
        return finder
    }

    func updateUIView(_ finder: Finder, context: Context) {}

    final class Finder: UIView {
        private let newest: NewestMessage
        private weak var list: UIScrollView?
        private var frames: CADisplayLink?
        private var lastFrame: CFTimeInterval = 0
        /// Until then the page is still being pushed, and the list has to be in place at once.
        private var arrival: CFTimeInterval = 0

        init(newest: NewestMessage) {
            self.newest = newest
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("made in code only") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // It holds this view, so it has to end when the page goes.
            frames?.invalidate()
            frames = nil
            guard window != nil else { return }
            list = enclosingList
            lastFrame = CACurrentMediaTime()
            arrival = lastFrame + 1
            let frames = CADisplayLink(target: self, selector: #selector(frame(_:)))
            frames.add(to: .main, forMode: .common)
            self.frames = frames
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            openAtNewest()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            openAtNewest()
        }

        /// SwiftUI opens the list a whole bottom inset away from its end. Layout comes before the
        /// frame is drawn, so that is never seen; `frame(_:)` alone would be one frame late.
        private func openAtNewest() {
            guard CACurrentMediaTime() < arrival, let list else { return }
            newest.watch(list, share: 1)
        }

        private var enclosingList: UIScrollView? {
            var outer = superview
            while let view = outer, !(view is UIScrollView) { outer = view.superview }
            return outer as? UIScrollView
        }

        /// The list goes along with the keyboard: most of the way in a quarter second, whatever
        /// frames were dropped.
        @objc private func frame(_ frames: CADisplayLink) {
            guard let list else { return }
            let passed = max(0, frames.timestamp - lastFrame)
            lastFrame = frames.timestamp
            let share = frames.timestamp < arrival ? 1 : 1 - exp(-12 * passed)
            newest.watch(list, share: share)
        }
    }
}

extension UIScrollView {
    /// From here to where the last row rests on the composer. Negative past it.
    fileprivate var wayToNewest: CGFloat {
        let insets = adjustedContentInset
        let end = max(-insets.top, contentSize.height + insets.bottom - bounds.height)
        return end - contentOffset.y
    }
}
