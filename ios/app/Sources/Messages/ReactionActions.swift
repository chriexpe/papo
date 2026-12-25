//! What a message's chips and its menu can do about the reactions to it. The conversation it is in
//! carries that out.

import PapoFFI
import PapoModel
import SwiftUI

struct ReactionActions {
    /// What a menu offers first, the most used one at the front. Only those that can be drawn.
    let quick: () -> [QuickReaction]

    /// Whether the account may take part in a reaction that is there, or leave it.
    let mayToggle: (_ reaction: MessageRow.Reaction) -> Bool

    /// Adds the account's reaction, or takes it back, and tells when that does not go.
    let toggle: (_ emoji: FfiReactionEmoji, _ message: MessageRow) -> Void

    /// Lets the person look for another emoji to react with.
    let choose: (_ message: MessageRow) -> Void

    /// Shows who reacted with this emoji, or with the first one there is.
    let view: (_ message: MessageRow, _ emoji: FfiReactionEmoji?) -> Void
}

struct QuickReaction: Identifiable {
    let emoji: FfiReactionEmoji
    /// What VoiceOver says for it.
    let name: String
    let picture: UIImage

    var id: FfiReactionEmoji { emoji }
}
