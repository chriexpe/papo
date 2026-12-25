//! What the panel over the composer shows for emoji: every one there is. A pick goes into the text
//! where the caret is, and the panel stays for the next one.

import PapoModel
import SwiftUI

struct ComposerEmoji: View {
    let composer: Composer
    let account: OpenAccount
    let panel: ComposerPanel
    let isSearching: FocusState<Bool>.Binding

    var body: some View {
        EmojiPicker(account: account, isSearchFocused: isSearching) { emoji in
            guard let written = account.emojis.written(emoji) else { return }
            composer.editText { $0.put(written) }
        } pulled: { isUp in
            panel.resize(toTall: isUp)
        }
    }
}
