//! What the panel over the composer shows: every emoji, or GIFs. The person changes between the two in
//! the panel itself, which always begins with the emoji.

import PapoModel
import SwiftUI

struct ComposerPicker: View {
    let composer: Composer
    let account: OpenAccount
    let panel: ComposerPanel
    let isSearching: FocusState<Bool>.Binding
    /// A GIF went out.
    let sent: () -> Void

    private enum Part { case emoji, gifs }

    @State private var part = Part.emoji

    var body: some View {
        // A message that is edited cannot take a GIF.
        let hasGifs = composer.edit == nil
        VStack(spacing: 0) {
            if hasGifs { parts }
            if hasGifs, part == .gifs {
                ComposerGifs(
                    composer: composer, account: account, panel: panel, isSearching: isSearching,
                    sent: sent)
            } else {
                ComposerEmoji(
                    composer: composer, account: account, panel: panel, isSearching: isSearching)
            }
        }
    }

    private var parts: some View {
        Picker(selection: $part) {
            Text("Emoji").tag(Part.emoji)
            Text("GIFs").tag(Part.gifs)
        } label: {
            Text("Emoji or GIFs")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}
