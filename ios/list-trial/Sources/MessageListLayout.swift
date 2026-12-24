//! ChatLayout, with two things put right that the trial ran into in version 2.5.2. What the list does
//! with it is `MessageListController`'s.

import ChatLayout
import UIKit

final class MessageListLayout: CollectionViewChatLayout {
    /// The rows that the list showed when it was last laid out. Nil while rows come and go, because
    /// their numbers change with that.
    var shownRows: ClosedRange<Int>?

    // ChatLayout hands out the objects that it keeps, and writes to them again whenever it is asked
    // for the same row, which it also does while UIKit makes that row's cell. UIKit then goes on
    // with an index path that no longer exists: opening at the last of 10,000 rows crashed in all
    // fourteen tries. So UIKit gets objects of its own.

    override func layoutAttributesForElements(in rect: CGRect)
        -> [UICollectionViewLayoutAttributes]?
    {
        super.layoutAttributesForElements(in: rect)?.map(Self.copy)
    }

    override func layoutAttributesForItem(at indexPath: IndexPath)
        -> UICollectionViewLayoutAttributes?
    {
        super.layoutAttributesForItem(at: indexPath).map(Self.copy)
    }

    private static func copy(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes
    {
        attributes.copy() as? UICollectionViewLayoutAttributes ?? attributes
    }

    override func prepare(forCollectionViewUpdates updates: [UICollectionViewUpdateItem]) {
        shownRows = nil
        super.prepare(forCollectionViewUpdates: updates)
    }

    /// While the list scrolls, ChatLayout moves it by what a row's height was guessed wrong, also for
    /// a row that comes in below the ones on the screen. Those would jump, and nothing above the new
    /// row has changed.
    override func invalidationContext(
        forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes,
        withOriginalAttributes original: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(
            forPreferredLayoutAttributes: preferred, withOriginalAttributes: original)
        if let shownRows, original.indexPath.item > shownRows.upperBound {
            context.contentOffsetAdjustment.y = 0
        }
        return context
    }
}
