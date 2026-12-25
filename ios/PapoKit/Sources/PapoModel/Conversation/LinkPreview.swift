//! What the server found behind a message's links, as a row shows it: a card, or only a picture.
//! The SDK picks which links get one and in what order. What a card shows is `LinkCard`'s.

public import Foundation
public import PapoFFI

public struct LinkPreview: Identifiable, Sendable {
    /// The backend's name for it, the same for as long as the message lives.
    public let id: String
    /// Where a tap leads; nil for a card that an app wrote itself.
    public let page: URL?
    public let shown: Shown

    public enum Shown: Sendable {
        case card(LinkCard)
        /// A link straight to a picture shows as that picture alone.
        case picture(FfiCardPicture)
    }

    public var card: LinkCard? {
        if case .card(let card) = shown { card } else { nil }
    }
}

extension FfiMessage {
    /// Nothing is loaded for them.
    func previews() -> [LinkPreview] {
        linkPreviews().map { preview in
            switch preview {
            case .card(let card):
                let view = card.snapshot()
                return LinkPreview(
                    id: view.embedId, page: view.page?.url, shown: .card(LinkCard(card, view)))
            case .media(let id, let page, _, let picture):
                return LinkPreview(id: id, page: page?.url, shown: .picture(picture))
            }
        }
    }
}

extension FfiPageLink {
    fileprivate var url: URL? { URL(string: address) }
}
