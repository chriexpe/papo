//! Papo's top pill in Apple's glass.

import SwiftUI

/// One glass surface that holds a screen's title row and what belongs under it, and below them the
/// call that runs.
struct TopPill<Content: View>: View {
    /// Not where the screen shows the call in another way.
    var showsCall = true
    @ViewBuilder let content: Content

    private let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, minHeight: 54)
            if showsCall {
                CallRow().transition(.blurReplace)
            }
        }
        .clipShape(shape)
        .glassEffect(.regular, in: shape)
        .menusOpenPastThis()
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.callMotion, value: showsCall)
        .movesWithCall()
    }
}
