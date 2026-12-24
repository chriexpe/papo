//! The trial of the conversation's scrolling: which arrangement of the list a launch uses, and what
//! they share. LOOK_SCROLL names one; without it the list is the present one.

import SwiftUI

enum ScrollTrial: String {
    case offset, prompt, clamp, untargeted, anchored, control

    static let current =
        ProcessInfo.processInfo.environment["LOOK_SCROLL"].flatMap(ScrollTrial.init) ?? .control

    /// `ScrollPosition()` holds nothing, so there is no edge for SwiftUI to place again.
    var opening: ScrollPosition {
        switch self {
        case .untargeted, .control: ScrollPosition(edge: .bottom)
        case .offset, .prompt, .clamp, .anchored: ScrollPosition()
        }
    }
}

/// Who moves the list. A reference, so a scroll never redraws the screen.
final class ListHold {
    /// The list keeps to its newest message until the person leaves it.
    var follows = true
    /// The scroll that the newest-messages button asked for is not over yet.
    var returning = false
    /// A finger, its momentum or an animated scroll moves the list.
    var moving = false
    /// What `scrollTo(y:)` needs to rest the newest message on the composer.
    var endY: CGFloat = 0

    func changed(to phase: ScrollPhase, _ list: ScrollGeometry) {
        moving = phase != .idle
        if phase == .tracking || phase == .interacting {
            follows = false
            returning = false
        }
        if phase == .idle {
            if returning || list.isAtEnd { follows = true }
            returning = false
        }
    }

    /// At rest a list is never past its end, and never short of it while it follows.
    func isMisplaced(past: CGFloat) -> Bool {
        !moving && (past > 1 || (follows && past < -1))
    }
}

nonisolated extension ScrollGeometry {
    /// The `scrollTo(y:)` that rests the last row on the composer. `containerSize` is the room
    /// between the bars, and a position counts from below the top bar.
    var endY: CGFloat { max(0, contentSize.height - containerSize.height) }

    /// Points past the end: 0 at the end, negative short of it.
    var past: CGFloat { contentOffset.y + contentInsets.top - endY }

    var isAtEnd: Bool { endY == 0 || past >= -40 }
}
