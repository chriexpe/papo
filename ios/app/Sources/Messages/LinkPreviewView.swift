//! What a link in a message leads to: the card of its page, or a picture alone, which opens in the
//! viewer.

import PapoFFI
import PapoModel
import SwiftUI

struct LinkPreviewView: View {
    let preview: LinkPreview
    let account: OpenAccount
    /// Shows what a card has no room for. Nil where nothing can be opened.
    let reader: CardReader?

    @Environment(AppModel.self) private var model

    var body: some View {
        switch preview.shown {
        case .card(let card):
            LinkCardView(
                preview: preview, card: card.beside(model.settings.cardLinks), account: account,
                reader: reader)
        case .picture(let picture):
            MessagePicture(pictures: [.page(picture)], account: account)
        }
    }
}
