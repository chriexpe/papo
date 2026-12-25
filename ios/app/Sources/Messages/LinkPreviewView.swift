//! What a link in a message leads to: the card of its page, or a picture alone, which opens in the
//! viewer.

import PapoFFI
import PapoModel
import SwiftUI

struct LinkPreviewView: View {
    let preview: LinkPreview
    let account: OpenAccount

    var body: some View {
        switch preview.shown {
        case .card(let card):
            LinkCardView(preview: preview, card: card, account: account)
        case .picture(let picture):
            MessagePicture(pictures: [.page(picture)], account: account)
        }
    }
}
