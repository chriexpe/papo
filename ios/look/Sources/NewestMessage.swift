//! Keeps a conversation at its newest message while the bars and the keyboard around it change.
//!
//! SwiftUI can hold a list at an edge, but since iOS 26 it goes past the end by the whole bottom
//! inset each time that inset changes. So nothing here holds an edge: the list is sent to an offset
//! worked out from its own geometry.

import SwiftUI

/// Who moves the list. A reference, so that a scroll does not redraw the screen.
final class NewestMessage {
    /// The list stays at its newest message until the person leaves it.
    private var follows = true
    /// The scroll that a button asked for is not over yet.
    private var returning = false
    /// A finger, its momentum or an animated scroll moves the list.
    private var moving = false
    /// Where `scrollTo(y:)` rests the newest message on the composer.
    private(set) var offset: CGFloat = 0

    func leave() { follows = false }

    func comeBack() { returning = true }

    func changed(to phase: ScrollPhase, _ list: ScrollGeometry) {
        moving = phase != .idle
        switch phase {
        case .tracking, .interacting:
            follows = false
            returning = false
        case .idle:
            if returning || list.isAtNewest { follows = true }
            returning = false
        default:
            break
        }
    }

    /// The offset that puts a resting list right: it is never past its end, and not short of it
    /// while it follows.
    func correction(_ list: ScrollGeometry) -> CGFloat? {
        guard list.containerSize.height > 0 else { return nil }
        offset = list.newestOffset
        let isMisplaced = list.pastNewest > 1 || (follows && list.pastNewest < -1)
        return !moving && isMisplaced ? offset : nil
    }
}

nonisolated extension ScrollGeometry {
    /// `containerSize` is the room between the bars, and an offset counts from below the top one.
    fileprivate var newestOffset: CGFloat { max(0, contentSize.height - containerSize.height) }

    /// Points past the end: 0 at the end, negative short of it.
    fileprivate var pastNewest: CGFloat { contentOffset.y + contentInsets.top - newestOffset }

    /// Within about one line of the end.
    var isAtNewest: Bool { newestOffset == 0 || pastNewest >= -40 }
}
