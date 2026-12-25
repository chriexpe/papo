//! The panel "Emoji", which opens from a message's menu to react with any emoji there is.

import PapoFFI
import PapoModel
import SwiftUI

struct ReactionEmojiPanel: View {
    let account: OpenAccount
    let pick: (FfiReactionEmoji) -> Void

    @FocusState private var isSearchFocused: Bool

    var body: some View {
        Panel(title: "Emoji") {
            EmojiPicker(account: account, isSearchFocused: $isSearchFocused, pick: pick)
        }
    }
}
