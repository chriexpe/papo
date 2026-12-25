//! Room for something that unfolds and must not cover the whole screen.

import SwiftUI

/// As high as its one view, up to a limit. A frame with a greatest height is always that high.
nonisolated struct AtMost: Layout {
    let height: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let limited = ProposedViewSize(
            width: proposal.width, height: min(proposal.height ?? height, height))
        return subviews.first?.sizeThatFits(limited) ?? .zero
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
