//! What scrolling does in a panel of things to pick: they stand still while it lasts, and a finger that
//! pulls at an end of them pulls the panel.

import SwiftUI

extension View {
    /// Goes on the panel's scroll view. `pulled` hears that a finger has pulled it up, or down from its
    /// beginning.
    func pickerScrolling(
        motion: EmojiMotion, pulled: ((_ isUp: Bool) -> Void)?
    ) -> some View {
        modifier(PickerScrolling(motion: motion, pulled: pulled))
    }
}

private struct PickerScrolling: ViewModifier {
    let motion: EmojiMotion
    let pulled: ((_ isUp: Bool) -> Void)?

    /// Where the grid was when a finger began to move it.
    @State private var pullStart: CGFloat?

    /// Less than this is no pull, only an unsteady finger.
    private static let leastPull: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.immediately)
            .onScrollPhaseChange { before, phase, context in
                motion.follow(isScrolling: phase != .idle)
                followPull(from: before, to: phase, at: context.geometry.contentOffset.y)
            }
    }

    private func followPull(from before: ScrollPhase, to phase: ScrollPhase, at place: CGFloat) {
        if phase == .interacting {
            pullStart = pullStart ?? place
        } else if before == .interacting, let start = pullStart {
            pullStart = nil
            if place > start + Self.leastPull { pulled?(true) }
            if start <= 0, place < -Self.leastPull { pulled?(false) }
        }
    }
}
