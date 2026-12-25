//! Rows that belong together, one right under the other: round where the block ends, and nearly
//! square between two rows.

import SwiftUI

extension View {
    /// The ground of one row of a block. The gap below is the block's own.
    func blockRow(isFirst: Bool = true, isLast: Bool = true) -> some View {
        let (end, inside): (CGFloat, CGFloat) = (18, 4)
        return background(
            Color.papoRow,
            in: UnevenRoundedRectangle(
                topLeadingRadius: isFirst ? end : inside,
                bottomLeadingRadius: isLast ? end : inside,
                bottomTrailingRadius: isLast ? end : inside,
                topTrailingRadius: isFirst ? end : inside, style: .continuous)
        )
        .padding(.bottom, isLast ? 0 : 2)
    }
}
