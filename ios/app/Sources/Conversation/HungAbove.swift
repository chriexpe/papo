//! Hangs a list on the bar below it, so that whatever moves the bar, the keyboard or a longer draft,
//! takes the list along in the same frames. SwiftUI tells in one step how far the keyboard will
//! come, so a list that moves itself jumps ahead.

import SwiftUI

/// Goes in the bar's background.
struct HungAbove<List: View>: View {
    /// The screen's. The list is that much higher than the bar, wherever the bar is: it begins above
    /// the screen, and the rows that a closing keyboard brings back are there already.
    let height: CGFloat
    /// `top` is where the list's upper edge is on the screen, and `behind` how much of its lower end
    /// is behind the bar.
    @ViewBuilder let list: (_ top: CGFloat, _ behind: CGFloat) -> List

    /// More than the highest bar, which is one with files in it and a panel over it, and the edge of
    /// the screen below.
    private let behind: CGFloat = 700

    var body: some View {
        GeometryReader { bar in
            list(bar.frame(in: .global).minY - height, behind)
                .frame(height: height + behind)
                .offset(y: -height)
        }
    }
}
