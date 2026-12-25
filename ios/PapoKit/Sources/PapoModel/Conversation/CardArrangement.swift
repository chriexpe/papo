//! Where the parts of a link's card go in a row, and whether it has to offer "Read more". Both follow
//! from the card, the width and the sizes of its words, so a row never changes height when a picture
//! arrives, or after it was drawn.

public import Foundation

#if canImport(CoreGraphics)
    // Sizes can be compared only with this. On Linux, Foundation has it.
    import CoreGraphics
#endif

public struct CardArrangement: Equatable, Sendable {
    public let size: CGSize
    /// The room of each part, from the card's upper left corner. A part that does not show is missing.
    /// Words have the width of their column, which they need not fill. `more` begins where the text
    /// does that it goes on with, and so lies over it.
    public let places: [LinkCard.Part: CGRect]

    /// What only the screen can say about the words.
    public struct Ruler {
        /// How high a part is, with no more lines than the row allows it. A `room` leaves it only the
        /// whole lines that fit into so much height, but always one.
        let height: (_ part: LinkCard.Part, _ width: CGFloat, _ room: CGFloat?) -> CGFloat
        /// How high the text, the quote or the fields would be with one more line in each of them than
        /// the row allows.
        let heightWithMore: (_ part: LinkCard.Part, _ width: CGFloat) -> CGFloat
        /// How high the title is with no more than two lines.
        let heightOfShortTitle: (_ width: CGFloat) -> CGFloat

        public init(
            height:
                @escaping (_ part: LinkCard.Part, _ width: CGFloat, _ room: CGFloat?) -> CGFloat,
            heightWithMore: @escaping (_ part: LinkCard.Part, _ width: CGFloat) -> CGFloat,
            heightOfShortTitle: @escaping (_ width: CGFloat) -> CGFloat
        ) {
            self.height = height
            self.heightWithMore = heightWithMore
            self.heightOfShortTitle = heightOfShortTitle
        }
    }

    /// Between two parts.
    fileprivate static let gap: CGFloat = 6
    /// Between a tile and the words beside it.
    fileprivate static let gapBesideTile: CGFloat = 10
    private static let narrowestTile: CGFloat = 135

    /// `narrowestWords` is how wide a column still can be read, in points at the person's text size.
    /// `opensMore` is false where nothing can be opened, and so nothing is offered.
    public init(
        of card: LinkCard, width: CGFloat, narrowestWords: CGFloat, opensMore: Bool, ruler: Ruler
    ) {
        let layout = Layout(card: card, width: width, opensMore: opensMore, ruler: ruler)
        if let tile = Self.tileBesideWords(card, width, narrowestWords, ruler) {
            self = layout.beside(tile)
        } else {
            self = layout.stacked
        }
    }

    fileprivate init(size: CGSize, places: [LinkCard.Part: CGRect]) {
        self.size = size
        self.places = places
    }

    /// Nil where the picture goes under the words: a long title, fields and a quote need the width.
    private static func tileBesideWords(
        _ card: LinkCard, _ width: CGFloat, _ narrowestWords: CGFloat, _ ruler: Ruler
    ) -> CGSize? {
        let widest = width - gapBesideTile - narrowestWords
        guard widest >= narrowestTile, card.fields.isEmpty, card.quote == nil,
            let tile = card.tile(within: widest)
        else { return nil }
        guard card.title != nil else { return tile }
        let words = width - tile.width - gapBesideTile
        let isShort =
            ruler.height(.title, words, nil) <= ruler.heightOfShortTitle(words) + 0.5
        return isShort ? tile : nil
    }
}

private struct Layout {
    let card: LinkCard
    let width: CGFloat
    let opensMore: Bool
    let ruler: CardArrangement.Ruler

    // MARK: - One under the other

    var stacked: CardArrangement {
        var column = Column(width: width)
        let hasMore = hasMore(at: width, cutText: isCut(.text, width))
        for part in card.parts where part != .more || hasMore {
            if part == .media, let tile = card.tile(within: width) {
                column.add(part, height: tile.height, width: tile.width)
            } else {
                column.add(part, height: ruler.height(part, width, nil))
            }
        }
        column.spread(.more, over: isCut(.text, width) ? .text : nil)
        return CardArrangement(size: column.size, places: column.places)
    }

    // MARK: - Words beside a tile

    /// The words that do not fit beside the tile are cut, down to one line.
    func beside(_ tile: CGSize) -> CardArrangement {
        var words = Column(
            width: width - tile.width - CardArrangement.gapBesideTile,
            left: tile.width + CardArrangement.gapBesideTile)
        let parts = card.parts.filter { $0 != .media && $0 != .address }
        let others = parts.filter { $0 != .text && $0 != .more }
            .map { ruler.height($0, words.width, nil) + CardArrangement.gap }.reduce(0, +)

        let room = tile.height - others
        let isCut =
            parts.contains(.text)
            && (isCut(.text, words.width) || ruler.height(.text, words.width, nil) > room)
        let hasMore = parts.contains(.more) && hasMore(at: words.width, cutText: isCut)
        let more = hasMore ? ruler.height(.more, words.width, nil) + CardArrangement.gap : 0
        for part in parts where part != .more || hasMore {
            let room = part == .text ? max(room - more, 1) : nil
            words.add(part, height: ruler.height(part, words.width, room))
        }
        words.spread(.more, over: isCut ? .text : nil)

        var card = Column(width: width)
        card.places = words.places
        card.places[.media] = CGRect(origin: .zero, size: tile)
        card.end = max(tile.height, words.end)
        if self.card.parts.contains(.address) {
            card.add(.address, height: ruler.height(.address, width, nil))
        }
        return CardArrangement(size: card.size, places: card.places)
    }

    // MARK: - What had no room

    private func hasMore(at width: CGFloat, cutText: Bool) -> Bool {
        opensMore
            && card.hasMore(
                cutText: cutText, cutQuote: isCut(.quote, width), cutFields: isCut(.fields, width))
    }

    private func isCut(_ part: LinkCard.Part, _ width: CGFloat) -> Bool {
        guard card.parts.contains(part) else { return false }
        return ruler.heightWithMore(part, width) > ruler.height(part, width, nil) + 0.5
    }
}

/// Parts one under the other.
private struct Column {
    let width: CGFloat
    var left: CGFloat = 0
    var places: [LinkCard.Part: CGRect] = [:]
    /// Where the last one ends.
    var end: CGFloat = 0

    var size: CGSize { CGSize(width: width, height: end) }

    /// Without a `width` it gets the column's.
    mutating func add(_ part: LinkCard.Part, height: CGFloat, width: CGFloat? = nil) {
        let top = end > 0 ? end + CardArrangement.gap : 0
        places[part] = CGRect(x: left, y: top, width: width ?? self.width, height: height)
        end = top + height
    }

    /// Lets one part begin where a part above it does, so that it lies over that one too.
    mutating func spread(_ part: LinkCard.Part, over above: LinkCard.Part?) {
        guard let place = places[part], let top = above.flatMap({ places[$0]?.minY }) else {
            return
        }
        places[part] = CGRect(x: left, y: top, width: width, height: place.maxY - top)
    }
}
