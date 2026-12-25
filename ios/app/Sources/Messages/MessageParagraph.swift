//! A paragraph of a message, and what a tap reveals of it. Its size is the same before and after.

import PapoModel
import SwiftUI

struct MessageParagraph: View {
    let runs: [MessageText.Run]
    let style: MessageTextStyle
    @Binding var revealed: Set<Int>

    var body: some View {
        content.accessibilityIdentifier("message-text")
    }

    @ViewBuilder private var content: some View {
        let hidden = runs.spoilers.subtracting(revealed)
        if hidden.isEmpty {
            words(hiding: [])
        } else {
            // A tap that misses the spoiler opens it too: one word is a small thing to hit.
            words(hiding: hidden)
                .contentShape(.rect)
                .onTapGesture { revealed.formUnion(hidden) }
                .accessibilityLabel(Text(verbatim: spoken(hiding: hidden)))
                .accessibilityAddTraits(.isButton)
        }
    }

    @ViewBuilder private func words(hiding hidden: Set<Int>) -> some View {
        if runs.emoji.isEmpty {
            Text(
                AttributedString(
                    runs, names: style.names, hiding: hidden, leadsToPeople: style.leadsToPeople))
        } else {
            EmojiParagraph(runs: runs, style: style, hidden: hidden)
        }
    }

    private func spoken(hiding hidden: Set<Int>) -> String {
        runs.words(style.names) { index, words in
            hidden.contains(index)
                ? String(localized: "Hidden spoiler. Tap to reveal.") : words
        }
    }
}
