//! Lays the parts of a link's card out as `CardArrangement` says, in one pass: whether a text is cut is
//! found out while its row is measured, by asking a hidden copy with one more line. Nothing about the
//! card changes after that.

import PapoModel
import SwiftUI

nonisolated struct CardLayout: Layout {
    let card: LinkCard
    /// How wide a column of words beside a picture has to be, in points.
    let narrowestWords: CGFloat
    /// Whether "Read more" leads anywhere.
    let opensMore: Bool

    /// What a view in the layout is.
    enum Piece: Hashable, Sendable {
        case part(LinkCard.Part)
        /// The part with one more line than the row allows. Nobody sees it.
        case withMore(LinkCard.Part)
        /// The title with two lines at most. Nobody sees it.
        case shortTitle
    }

    fileprivate struct PieceKey: LayoutValueKey {
        static let defaultValue: Piece? = nil
    }

    /// By width. A row is measured several times before it is drawn.
    typealias Cache = [CGFloat: CardArrangement]

    func makeCache(subviews: Subviews) -> Cache { [:] }

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) -> CGSize {
        arrangement(proposal.width, subviews, &cache).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) {
        // From the proposal again: the card's own width is rounded and could give another height.
        let places = arrangement(proposal.width, subviews, &cache).places
        for subview in subviews {
            guard case .part(let part) = subview[PieceKey.self], let place = places[part] else {
                // No room makes "Read more" go, and the copies are hidden anyway.
                subview.place(at: bounds.origin, proposal: .zero)
                continue
            }
            subview.place(
                at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY),
                // A height that was rounded down would cost a text its last line.
                proposal: ProposedViewSize(width: place.width, height: place.height + 0.5))
        }
    }

    private func arrangement(
        _ proposed: CGFloat?, _ subviews: Subviews, _ cache: inout Cache
    ) -> CardArrangement {
        let width = max(min(proposed ?? .infinity, Self.widest), 1)
        if let known = cache[width] { return known }
        let arrangement = CardArrangement(
            of: card, width: width, narrowestWords: narrowestWords, opensMore: opensMore,
            ruler: ruler(subviews))
        cache[width] = arrangement
        return arrangement
    }

    /// For a proposal without an end.
    private static let widest: CGFloat = 1000

    private func ruler(_ subviews: Subviews) -> CardArrangement.Ruler {
        let pieces = Dictionary(
            subviews.compactMap { subview in subview[PieceKey.self].map { ($0, subview) } },
            uniquingKeysWith: { first, _ in first })
        func height(_ piece: Piece, _ width: CGFloat, _ room: CGFloat? = nil) -> CGFloat {
            pieces[piece]?.sizeThatFits(ProposedViewSize(width: width, height: room)).height ?? 0
        }
        return CardArrangement.Ruler(
            height: { height(.part($0), $1, $2) },
            heightWithMore: { height(.withMore($0), $1) },
            heightOfShortTitle: { height(.shortTitle, $0) })
    }
}

extension View {
    /// Says what it is to `CardLayout`.
    func piece(_ part: LinkCard.Part) -> some View {
        layoutValue(key: CardLayout.PieceKey.self, value: .part(part))
    }

    /// Only for being measured by `CardLayout`.
    func measured(_ piece: CardLayout.Piece) -> some View {
        hidden().layoutValue(key: CardLayout.PieceKey.self, value: piece)
    }
}
