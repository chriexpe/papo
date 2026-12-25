//! The button in the field that opens the panel with every emoji, and with GIFs, in the keyboard's
//! place, and closes it again.

import SwiftUI

struct EmojiButton: View {
    let panel: ComposerPanel
    let isWriting: FocusState<Bool>.Binding
    /// Whether the panel has GIFs as well now.
    let offersGifs: Bool

    var body: some View {
        Button(action: toggle) {
            Image("smile")
                .foregroundStyle(panel.isOpen ? Color.papoLink : .papoMuted)
                .frame(width: 40, height: 40)
                .background(panel.isOpen ? Color.papoSelected : .clear, in: .circle)
                .frame(width: 44, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(offersGifs ? "Emoji and GIFs" : "Emoji")
        .accessibilityAddTraits(panel.isOpen ? .isSelected : [])
        .accessibilityIdentifier("emoji")
    }

    private func toggle() {
        if panel.isOpen { return panel.close() }
        panel.open()
        isWriting.wrappedValue = false
    }
}
