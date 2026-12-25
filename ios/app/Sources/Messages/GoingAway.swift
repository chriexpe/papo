//! What a message's row shows while its deletion is on its way.

import SwiftUI

/// Fades the message.
struct GoingAway: ViewModifier {
    let isGoing: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isGoing ? 0.5 : 1)
            .overlay {
                // The message has several elements for VoiceOver, and none that stands for all.
                if isGoing {
                    Color.clear
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityLabel("Deleting")
                }
            }
    }
}
