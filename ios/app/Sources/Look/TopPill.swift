//! Papo's top pill in Apple's glass.

import SwiftUI

/// One glass surface that holds a screen's title row and what belongs under it.
struct TopPill<Content: View>: View {
    @ViewBuilder let content: Content

    private let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)

    var body: some View {
        content
            .frame(maxWidth: .infinity, minHeight: 54)
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
            .menusOpenPastThis()
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
    }
}
