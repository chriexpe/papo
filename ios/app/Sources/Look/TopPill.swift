//! Papo's top pill in Apple's glass, and the fade behind the clock above it.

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

/// What scrolls past a pill that lies over a list fades behind the clock. iOS does this only for a
/// pill that is inside a safe area bar.
struct TopFade: View {
    let colour: Color

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: colour.opacity(0.82), location: 0),
                .init(color: colour.opacity(0.8), location: 0.55),
                .init(color: colour.opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        // Down to the bottom of the title row.
        .frame(height: 118)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
