//! Reading the cards of one conversation or of what a search found: which of them show less than there
//! is, and the panel with all of one.

import PapoModel
import SwiftUI

@Observable
final class CardReader {
    /// Nil while the panel is closed.
    fileprivate var shown: LinkPreview?
    /// The cards that have no room for all they say. Only a card that was drawn is known.
    private(set) var cutCards: Set<LinkPreview.ID> = []

    func open(_ preview: LinkPreview) { shown = preview }

    func tellCut(_ preview: LinkPreview) {
        // A change would draw every row with a card again.
        if !cutCards.contains(preview.id) { cutCards.insert(preview.id) }
    }
}

extension View {
    /// Shows the panel when `reader` is asked for it.
    func readsCards(_ reader: CardReader, of account: OpenAccount) -> some View {
        modifier(ReadsCards(reader: reader, account: account))
    }
}

private struct ReadsCards: ViewModifier {
    let reader: CardReader
    let account: OpenAccount

    func body(content: Content) -> some View {
        @Bindable var reader = reader
        content.sheet(item: $reader.shown) { preview in
            if let card = preview.card {
                CardPanel(card: card, page: preview.page, account: account)
            }
        }
    }
}
