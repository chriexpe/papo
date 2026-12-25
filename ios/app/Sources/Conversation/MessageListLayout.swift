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

/// Tells its layout which rows it shows, and its controller when it laid them out. Knows its end.
final class MessageCollection: UICollectionView {
    var didLayOut: (() -> Void)?

    /// How far its end is below what shows, with the room under the last row.
    var hiddenBelow: CGFloat {
        collectionViewLayout.collectionViewContentSize.height
            - (bounds.maxY - adjustedContentInset.bottom)
    }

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

    /// Shows the last row to its end, at once. ChatLayout keeps the end in sight, except for a row
    /// that takes the place of the last one, as a message does once the server has it: it goes where
    /// a row of the guessed height would show, and the rest of it ends up behind the composer.
    func reachEnd() {
        UIView.performWithoutAnimation {
            // Rows are measured when they come near, so the end can move on meanwhile.
            for _ in 1...3 where hiddenBelow >= 1 {
                contentOffset.y += hiddenBelow
                layoutIfNeeded()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        (collectionViewLayout as? MessageListLayout)?.lastShownRow =
            indexPathsForVisibleItems.map(\.item).max()
        didLayOut?()
    }
}
