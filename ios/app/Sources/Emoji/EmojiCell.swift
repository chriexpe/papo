//! One emoji in a grid, to be picked.

import PapoFFI
import PapoModel
import SwiftUI

struct EmojiCell: View {
    let emoji: FfiReactionEmoji
    let account: OpenAccount
    let motion: EmojiMotion
    let pick: () -> Void

    var body: some View {
        if case .custom(let id) = emoji, let known = account.emojis[id] {
            button.modifier(ServerEmojiMenu(emoji: known, account: account, motion: motion))
        } else {
            button
        }
    }

    private var button: some View {
        Button(action: pick) {
            picture.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: emoji.name(for: account)))
        .accessibilityIdentifier("emoji-cell")
    }

    /// As large on every iPhone and in every text size: eight have to fit beside each other.
    @ViewBuilder private var picture: some View {
        switch emoji {
        case .unicode(let glyph): Text(verbatim: glyph).font(.system(size: 26))
        case .custom(let id):
            MovingEmoji(emojiId: id, side: 30, account: account, motion: motion)
        }
    }
}
