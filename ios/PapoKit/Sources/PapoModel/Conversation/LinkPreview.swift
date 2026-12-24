//! What the server found behind a message's links, as a row shows it: a card, or only a picture.
//! The SDK picks which links get one and in what order. Drawing is the screen's.

public import Foundation
public import PapoFFI

public struct LinkPreview: Identifiable, Sendable {
    public let id: String
    /// Where a tap leads; nil for a card that an app wrote itself.
    public let page: URL?
    public let picture: FfiCardPicture?
    /// Nil for a link straight to a picture, which shows as that picture alone.
    public let card: Card?

    public struct Card: Sendable {
        /// The site, and who wrote it there.
        public let source: [String]
        public let title: String?
        public let text: String?
        /// A post that this one quotes.
        public let quote: String?
        public let fields: [FfiCardField]
        public let footer: String?
        public let colour: FfiRgb?
        /// How many more pictures the page has than the one that shows.
        public let morePictures: Int
        /// Where the link leads, which the message's text leaves out then.
        public let address: String?
        /// The most lines of `text`, and of `quote`. Nil shows all of it: a card without a page has
        /// no other place to read it.
        public let textLines: Int?
        public let quoteLines: Int?
    }
}

extension FfiMessage {
    /// Nothing is loaded for them.
    func previews() -> [LinkPreview] {
        linkPreviews().map { preview in
            switch preview {
            case .card(let card): LinkPreview(card)
            case .media(let id, let page, _, let picture):
                LinkPreview(id: id, page: page?.url, picture: picture, card: nil)
            }
        }
    }
}

extension LinkPreview {
    fileprivate init(_ card: FfiLinkCard) {
        let view = card.snapshot()
        let address = card.addressLine(display: .inCard)
        let quote = [view.details.quote?.authorName, view.details.quote?.text]
        id = view.embedId
        page = view.page?.url
        picture = view.picture
        self.card = Card(
            source: [view.provider, view.author].compactMap(\.self),
            title: view.title,
            text: view.description,
            quote: view.details.quote?.text == nil
                ? nil : quote.compactMap(\.self).joined(separator: ": "),
            fields: view.fields,
            footer: view.footer,
            colour: view.colour,
            morePictures: max(view.pictures.count - 1, 0),
            address: address.map { $0.host + $0.rest },
            textLines: view.page == nil ? nil : Int(view.bodyLines),
            quoteLines: view.page == nil ? nil : Int(view.quoteLines))
    }
}

extension FfiPageLink {
    fileprivate var url: URL? { URL(string: address) }
}
