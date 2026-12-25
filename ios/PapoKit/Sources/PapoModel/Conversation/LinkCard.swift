//! What the card of a link shows of its page, and in which order. The SDK says what kind of page it is
//! and how much of it a row holds; `CardArrangement` finds the room for it, and drawing is the app's.

public import Foundation
public import PapoFFI

public struct LinkCard: Sendable {
    public let kind: FfiCardKind
    /// The page's own colour, for the line beside the card.
    public let colour: FfiRgb?
    public let head: Head
    public let site: Site
    /// Nil for a post, whose author stands in its place.
    public let title: String?
    /// Who made a video.
    public let byline: String?
    public let text: String?
    /// The most lines of `text`, and of the quote's.
    public let textLines: Int
    public let quoteLines: Int
    public let fields: [FfiCardField]
    /// Those of a page of whose kind a card shows none.
    public let hiddenFields: [FfiCardField]
    /// A post that this one quotes.
    public let quote: Quote?
    public let media: LinkCardMedia?
    /// All that the page has, for looking at them. Empty beside a video, which they only announce.
    public let pictures: [FfiCardPicture]
    /// Whether the server kept only a part of the page's text or the quote's.
    public let isShortened: Bool
    /// When it was written, for a post.
    public let publishedAt: Date?
    public let footer: String?
    /// Where the link leads. See `beside`.
    public private(set) var address: FfiCardAddress?
    /// What VoiceOver calls the page.
    public let spokenTitle: String?
    /// Those that the card has something for, from top to bottom. `more` is among them where the card
    /// may have to offer the rest: whether it does depends on its room.
    public private(set) var parts: [Part]

    let source: FfiLinkCard

    public enum Part: Hashable, Sendable {
        case head, title, byline, text, fields, more, quote, media, published, footer, address
    }

    /// The first line, or the last one under a track.
    public enum Head: Hashable, Sendable {
        /// Who wrote a post.
        case author(Author)
        /// Where a post was written, as `r/…`, and by whom.
        case community(String, author: String?)
        /// The site alone, with who wrote it there.
        case site(author: String?)
        /// The site, with how long reading takes.
        case article(minutes: Int?)
        /// The picture says whose page it is.
        case onPicture
    }

    public struct Author: Hashable, Sendable {
        public let name: String
        /// With its `@`.
        public let handle: String?
        public let picture: FfiMediaSource?
    }

    public struct Site: Hashable, Sendable {
        /// Nil when nobody says whose page it is.
        public let name: String?
        public let icon: FfiMediaSource?
        /// Nil for a card without a page.
        public let host: String?
    }

    public struct Quote: Hashable, Sendable {
        public let author: String?
        public let handle: String?
        public let text: String?
    }
}

extension LinkCard {
    /// `view` is what `source` says of itself.
    init(_ source: FfiLinkCard, _ view: FfiLinkCardView) {
        let details = view.details
        self.source = source
        kind = view.kind
        colour = view.colour
        site = Site(name: view.provider, icon: details.siteIcon, host: view.page?.host)
        media = LinkCardMedia(view)
        pictures = media.map(\.showsPictures) == true ? view.allPictures : []
        head = Head(view, media)
        let isPostWithAuthor = if case .author = head { true } else { false }
        title = isPostWithAuthor || view.kind == .track ? nil : view.title
        byline = head == .onPicture ? view.author : nil
        text = view.kind == .track ? nil : view.description
        textLines = Int(view.bodyLines)
        quoteLines = Int(view.quoteLines)
        quote = details.quote.map(Quote.init)
        // A quoted post has their place.
        let named = quote == nil ? view.fields : []
        (fields, hiddenFields) = view.kind.showsFields ? (named, []) : ([], named)
        isShortened = details.truncated || details.quote?.truncated == true
        publishedAt = view.kind.isPost ? details.publishedAt.flatMap(Date.init(serverTime:)) : nil
        footer = view.footer
        address = source.addressLine(display: .inCard)
        spokenTitle = view.title ?? view.author

        let filled: [Part: Bool] = [
            .head: head.isFilled || (head != .onPicture && site.name != nil),
            .title: title != nil, .byline: byline != nil, .text: text != nil,
            .fields: !fields.isEmpty, .quote: quote != nil, .media: media != nil,
            .published: publishedAt != nil, .footer: footer != nil, .address: address != nil,
        ]
        parts = view.kind.order(
            quoteFirst: details.mediaFromQuote, isUnderPicture: head == .onPicture
        )
        .filter { filled[$0] ?? true }
    }

    /// The card as it shows below a text that draws its link like this. Only one that leaves the link
    /// out needs the card to say where that leads.
    public func beside(_ links: CardLinks) -> LinkCard {
        guard links != .inCard else { return self }
        var card = self
        card.address = nil
        card.parts.removeAll { $0 == .address }
        return card
    }

    /// Whether the card holds more than the row shows, given what of it had no room.
    func hasMore(cutText: Bool, cutQuote: Bool, cutFields: Bool) -> Bool {
        source.canPreview(
            bodyClipped: cutText, quoteClipped: cutQuote,
            fieldsClipped: cutFields || !hiddenFields.isEmpty)
    }

    /// The room of a tall picture, at most `width` wide, beside which the words may go. Nil for any
    /// other card.
    func tile(within width: CGFloat) -> CGSize? {
        let box = source.portraitTile(
            maxWidthPt: Float(min(max(width, 1), Self.largestTile.width)),
            maxHeightPt: Float(Self.largestTile.height))
        return box.map { CGSize(width: Double($0.widthPt), height: Double($0.heightPt)) }
    }

    private static let largestTile = CGSize(width: 180, height: 320)

    /// Whether its picture stands in a tile instead of taking the card's whole width.
    public var hasTile: Bool { tile(within: .infinity) != nil }
}

extension LinkCard.Head {
    fileprivate init(_ view: FfiLinkCardView, _ media: LinkCardMedia?) {
        let details = view.details
        switch (view.kind, media) {
        case (.post, _):
            if let name = details.authorName {
                self = .author(
                    LinkCard.Author(
                        name: name, handle: details.authorHandle, picture: details.avatar))
            } else {
                self = .site(author: nil)
            }
        case (.communityPost, _):
            self =
                details.community.map { .community($0, author: view.author) }
                ?? .site(author: view.author)
        case (_, .video): self = .onPicture
        case (.track, _): self = .site(author: nil)
        case (.article, _): self = .article(minutes: details.readingMinutes.map(Int.init))
        case (.video, _), (.generic, _): self = .site(author: view.author)
        }
    }
}

extension LinkCard.Head {
    /// Whether it says something by itself, without the site.
    fileprivate var isFilled: Bool {
        switch self {
        case .author, .community: true
        case .site(let author): author != nil
        case .article(let minutes): minutes != nil
        case .onPicture: false
        }
    }
}

extension LinkCard.Quote {
    fileprivate init(_ quote: FfiCardQuote) {
        self.init(author: quote.authorName, handle: quote.authorHandle, text: quote.text)
    }
}

extension FfiCardKind {
    fileprivate var isPost: Bool { self == .post || self == .communityPost }

    fileprivate var showsFields: Bool { self == .post || self == .article || self == .generic }

    /// `quoteFirst` is for pictures that belong to the quoted post.
    fileprivate func order(quoteFirst: Bool, isUnderPicture: Bool) -> [LinkCard.Part] {
        let parts: [LinkCard.Part] =
            switch self {
            case .post:
                [.head, .title, .text, .fields, .more]
                    + (quoteFirst ? [.quote, .media] : [.media, .quote]) + [.published]
            case .communityPost: [.head, .title, .text, .more, .media, .published]
            case .track: [.media, .head]
            case .video, .article, .generic:
                isUnderPicture
                    ? [.media, .title, .byline, .text, .more, .fields, .footer]
                    : [.head, .title, .text, .more, .fields, .media, .footer]
            }
        return parts + [.address]
    }
}
