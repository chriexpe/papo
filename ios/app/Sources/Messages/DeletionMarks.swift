//! What a message's row shows of its deletion: that it is on its way, and that it failed, with what
//! can be done then.

import PapoModel
import SwiftUI

/// Under the message. Until one of the two is chosen, what is sent afterwards does not go.
struct DeletionFailedLine: View {
    let tryAgain: () -> Void
    let dismiss: () -> Void

    var body: some View {
        // Beside each other only where the words of the language and the text size leave room.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { parts }
            VStack(alignment: .leading, spacing: 0) { parts }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("deletion-failed")
    }

    @ViewBuilder private var parts: some View {
        Text("Couldn’t delete the message.")
            .font(.caption)
            .foregroundStyle(Color.papoDangerText)
        HStack(spacing: 12) {
            LinkButton(name: "Try again", action: tryAgain)
            LinkButton(name: "Dismiss", action: dismiss)
        }
    }
}

/// Fades a message that is being deleted.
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
