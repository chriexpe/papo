//! The GIFs in the panel over the composer. A tap sends one at once, as a message of its own; what is
//! written stays in the field.

import PapoModel
import SwiftUI

struct ComposerGifs: View {
    let composer: Composer
    let account: OpenAccount
    let panel: ComposerPanel
    let isSearching: FocusState<Bool>.Binding
    let sent: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        GifPicker(
            account: account, reachesGiphy: model.searchesGifs, isSearchFocused: isSearching,
            pick: send
        ) { isUp in
            panel.resize(toTall: isUp)
        }
    }

    private func send(_ gif: LibraryGif) {
        panel.close()
        Task {
            switch await composer.send(gif) {
            case .admitted: sent()
            case .notAdmitted:
                model.outcomes.report(String(localized: "Couldn’t send this GIF."))
            case nil:
                model.outcomes.report(
                    String(localized: "It’s not clear whether this GIF was sent."))
            }
        }
    }
}
