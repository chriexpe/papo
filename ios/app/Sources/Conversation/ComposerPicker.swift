//! What the panel over the composer shows: every emoji, or GIFs. With one button for both, the person
//! changes between the two in the panel itself, which then always begins with the emoji.

import PapoModel
import SwiftUI

struct ComposerPicker: View {
    let composer: Composer
    let account: OpenAccount
    let panel: ComposerPanel
    let isSearching: FocusState<Bool>.Binding
    /// A GIF went out.
    let sent: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        let choice = model.pickerChoice(for: composer)
        VStack(spacing: 0) {
            if choice == .together { parts }
            if choice != .emoji, panel.part == .gifs {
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
        @Bindable var panel = self.panel
        return Picker(selection: $panel.part) {
            Text("Emoji").tag(PickerPart.emoji)
            Text("GIFs").tag(PickerPart.gifs)
        } label: {
            Text("Emoji or GIFs")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

extension AppModel {
    func pickerChoice(for composer: Composer) -> PickerChoice {
        PickerChoice(
            isEditing: composer.edit != nil, separatesGifs: settings.separatesGifButton)
    }

    /// What the panel is called now.
    func pickerName(for composer: Composer, at part: PickerPart) -> LocalizedStringKey {
        switch pickerChoice(for: composer) {
        case .emoji: "Emoji"
        case .together: "Emoji and GIFs"
        case .apart: part == .gifs ? "GIFs" : "Emoji"
        }
    }
}
