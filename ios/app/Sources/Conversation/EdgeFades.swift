//! How messages fade towards the edges of the screen, where they go on past the title and the
//! composer. iOS does this only for glass inside a safe area bar, not for glass over a list.

import SwiftUI

/// Goes over the messages, under the title: they fade behind the clock.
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

/// Goes between the messages and the composer, in the composer's background: they fade behind it,
/// and stay faint below it, around the home indicator and the corners of the keyboard.
struct BottomFade: View {
    let colour: Color

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [colour.opacity(0), colour.opacity(0.8)], startPoint: .top,
                endPoint: .bottom)
            // From the composer to the edge of the screen, however far that is.
            Color.clear
                .frame(height: 0)
                .background(colour.opacity(0.8), ignoresSafeAreaEdges: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
