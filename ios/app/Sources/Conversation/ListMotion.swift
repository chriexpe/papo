//! When the GIFs in a list of messages may move: not while it flies, nor while nobody looks at the
//! messages. It also tells them when to look whether they are on the screen, because the list keeps
//! rows far above and below it. The list says when it moved, and the page whether it is watched.

import SwiftUI

@Observable
final class ListMotion {
    /// Something else has the person's attention.
    var isHalted = false
    /// A finger moves the list or has just thrown it, or the list glides to a message.
    private(set) var isFlying = false
    /// Counts how often the list came to rest, or may show something else all the same.
    private(set) var rests = 0
    /// Where on the screen its messages show, as of then.
    @ObservationIgnored private(set) var room = CGRect.zero

    @ObservationIgnored private var lastStep = ContinuousClock.now
    @ObservationIgnored private var resting: Task<Void, Never>?

    /// Often the next swipe comes at once.
    private static let pause = Duration.milliseconds(120)

    /// The list made a step, or was laid out anew. A step that is not part of a flight, as when a
    /// message arrives, stops nothing.
    func listMoved(inFlight isInFlight: Bool, showing room: CGRect) {
        self.room = room
        if isInFlight {
            lastStep = .now
            if !isFlying { isFlying = true }
        }
        lookSoon()
    }

    /// Something new shows in the list, which UIKit places only after SwiftUI made it.
    func lookSoon() {
        guard resting == nil else { return }
        resting = Task {
            repeat {
                try? await Task.sleep(for: Self.pause)
            } while ContinuousClock.now - lastStep < Self.pause
            resting = nil
            isFlying = false
            rests += 1
        }
    }
}
