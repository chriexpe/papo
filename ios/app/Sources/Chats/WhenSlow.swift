//! Shows something only when it is still needed after a moment, so that what is over at once does
//! not flash by.

import SwiftUI

struct WhenSlow<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSlow = false

    var body: some View {
        VStack(spacing: 0) {
            if isSlow { content }
        }
        // A lazy list may skip what has no height, and with it the task.
        .frame(maxWidth: .infinity, minHeight: 1)
        .task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { isSlow = true }
        }
    }
}
