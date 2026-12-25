//! What a message's menu can do about the reactions to it. The conversation it is in carries that
//! out.

import PapoFFI
import PapoModel
import SwiftUI

struct ReactionActions {
    /// What a menu offers first, the most used one at the front. Only those that can be drawn.
    let quick: () -> [QuickReaction]

    /// Adds the account's reaction, or takes it back. Does nothing where that is not allowed.
    let toggle: (_ emoji: FfiReactionEmoji, _ message: MessageRow) -> Void
}

struct QuickReaction: Identifiable {
    let emoji: FfiReactionEmoji
    /// What VoiceOver says for it.
    let name: String
    let picture: UIImage

    var id: FfiReactionEmoji { emoji }
}
