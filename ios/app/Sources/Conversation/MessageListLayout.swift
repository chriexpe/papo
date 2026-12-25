//! ChatLayout, with what version 2.5.2 gets wrong for a long conversation put right, and the way a
//! new message comes in. When rows change and where the list goes is `MessageListController`'s.

import ChatLayout
import UIKit

/// The layout keeps the rows on screen in place while others change around them.
final class MessageListLayout: CollectionViewChatLayout {
    /// Rows below this one move nothing when their height turns out to be another than was guessed.
    /// Nil when every row may.
    var lastShownRow: Int?

    /// What `lastShownRow` is while the next changes are made, counted after them.
    var lastRowKept: Int?

    /// How far the list goes on below what shows of it.
    var hiddenBelow: CGFloat { collectionViewContentSize.height - visibleBounds.maxY }

    // ChatLayout hands out the objects that it keeps, and writes to them again whenever it is asked
    // for the same row, which it also does while UIKit makes that row's cell. UIKit then goes on
    // with an index path that no longer exists, and crashes far down a long conversation. So UIKit
    // gets objects of its own.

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
        // The rows have other numbers now.
        lastShownRow = lastRowKept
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
        if let lastShownRow, original.indexPath.item > lastShownRow {
            context.contentOffsetAdjustment.y = 0
        }
        return context
    }
}

/// Tells its layout which rows it shows, and its controller when it laid them out.
final class MessageCollection: UICollectionView {
    var didLayOut: (() -> Void)?

    init(layout: MessageListLayout) {
        super.init(frame: .zero, collectionViewLayout: layout)
        register(MessageCell.self, forCellWithReuseIdentifier: MessageCell.reuseIdentifier)
        contentInsetAdjustmentBehavior = .never
        // A row changes its height only when it is drawn again. ChatLayout calls the other way an
        // experiment, and refuses a height that a row takes by itself.
        selfSizingInvalidation = .disabled
        // As in ChatLayout's own example.
        isPrefetchingEnabled = false
        keyboardDismissMode = .interactive
        // Also when all messages fit, or a finger could not take the keyboard away there.
        alwaysBounceVertical = true
        backgroundColor = .clear
        accessibilityIdentifier = "messages"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code only") }

    override func layoutSubviews() {
        super.layoutSubviews()
        (collectionViewLayout as? MessageListLayout)?.lastShownRow =
            indexPathsForVisibleItems.map(\.item).max()
        didLayOut?()
    }
}
