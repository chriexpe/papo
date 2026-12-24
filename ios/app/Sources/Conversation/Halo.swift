//! Light at one edge of the messages, behind the glass there, which bends it: skipped messages lie
//! past that edge, and the nearer they are the stronger it is.

import SwiftUI

struct Halo: View {
    let edge: VerticalEdge
    /// From 0 to 1.
    let strength: Double

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .accentColor.opacity(0.4), location: 0),
                .init(color: .accentColor.opacity(0.22), location: 0.3),
                .init(color: .accentColor.opacity(0.06), location: 0.7),
                .init(color: .clear, location: 1),
            ],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: 136)
        .frame(maxHeight: .infinity, alignment: edge == .top ? .top : .bottom)
        .ignoresSafeArea()
        .opacity(strength)
        .animation(.easeOut(duration: 0.18), value: strength)
        .allowsHitTesting(false)
        // The hourglass says it.
        .accessibilityHidden(true)
    }
}
