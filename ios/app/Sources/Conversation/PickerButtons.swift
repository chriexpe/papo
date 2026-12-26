//! The buttons in the field that open the panel with every emoji and with GIFs in the keyboard's
//! place, and close it again: one for each, or one for both, as the person chose.

import SwiftUI

struct PickerButtons: View {
    let panel: ComposerPanel
    let isWriting: Binding<Bool>
    /// What the message can take now, and whether each has a button of its own.
    let choice: PickerChoice

    var body: some View {
        HStack(spacing: 0) {
            switch choice {
            case .emoji: button(nil, icon: "smile", name: "Emoji")
            case .together: button(nil, icon: "smile", name: "Emoji and GIFs")
            case .apart:
                button(.emoji, icon: "smile", name: "Emoji")
                button(.gifs, icon: "gif", name: "GIFs")
            }
        }
    }

    /// Nil opens the panel with all that it has.
    private func button(
        _ part: PickerPart?, icon: String, name: LocalizedStringKey
    ) -> some View {
        let isOpen = panel.isOpen && (part == nil || part == panel.part)
        return Button {
            if isOpen { return panel.close() }
            panel.open(at: part ?? .emoji)
            isWriting.wrappedValue = false
        } label: {
            Image(decorative: icon)
                .foregroundStyle(isOpen ? Color.papoLink : .papoMuted)
                .frame(width: 40, height: 40)
                .background(isOpen ? Color.papoSelected : .clear, in: .circle)
                .frame(width: 44, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOpen ? .isSelected : [])
        .accessibilityIdentifier(part == .gifs ? "gifs" : "emoji")
    }
}

enum PickerPart { case emoji, gifs }

enum PickerChoice {
    /// A message that is edited cannot take a GIF.
    case emoji
    /// One panel, in which the person changes between the two.
    case together
    case apart

    init(isEditing: Bool, separatesGifs: Bool) {
        self = isEditing ? .emoji : separatesGifs ? .apart : .together
    }
}
