//! What a finger does to the list of messages: it drags the list, and holds a message to open its menu.
//! Where the list goes meanwhile is `MessageListController`'s, and swiping a message to answer it
//! `SwipeToReply`'s.

import PapoModel
import UIKit

final class MessageListTouches: NSObject, UICollectionViewDelegate {
    /// A finger moves the list. Its momentum does not count.
    private(set) var isDragging = false
    private(set) var isMenuOpen = false

    var dragBegan: () -> Void = {}
    var dragEnded: () -> Void = {}

    private let drawn: MessageListRows
    /// What opens when a row is held.
    private let menu: (_ row: TimelineRow) -> UIMenu?

    init(on drawn: MessageListRows, menu: @escaping (_ row: TimelineRow) -> UIMenu?) {
        self.drawn = drawn
        self.menu = menu
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isDragging = true
        dragBegan()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        isDragging = false
        dragEnded()
    }

    /// UIKit's own hold menu: with SwiftUI's, the list would not know that one is open. A reaction
    /// under the message has a hold of its own.
    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let path = paths.first, drawn.all.indices.contains(path.item),
            let cell = collectionView.cellForItem(at: path),
            !cell.answersHold(at: collectionView.convert(point, to: cell)),
            let menu = menu(drawn.all[path.item].row)
        else { return nil }
        let configuration = UIContextMenuConfiguration(actionProvider: { _ in menu })
        configuration.preferredMenuElementOrder = .fixed
        return configuration
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfiguration menu: UIContextMenuConfiguration,
        highlightPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        (collectionView.cellForItem(at: indexPath) as? MessageCell)?.lifted
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfiguration menu: UIContextMenuConfiguration,
        dismissalPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        (collectionView.cellForItem(at: indexPath) as? MessageCell)?.lifted
    }

    func collectionView(
        _ collectionView: UICollectionView, willDisplayContextMenu menu: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        isMenuOpen = true
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willEndContextMenuInteraction menu: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        isMenuOpen = false
    }
}
