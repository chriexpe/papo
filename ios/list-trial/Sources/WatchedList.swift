//! A collection view that tells its layout which rows it shows, and that notices when this layout
//! moves them. A finger or its momentum sets the offset before the layout runs, so neither has a part
//! in that, and no frame has to come in time for it.

import UIKit

final class WatchedList: UICollectionView {
    /// Since it was last taken, in points, down being positive.
    private var movedByLayout: CGFloat = 0

    /// The longest that one layout has taken since a moment began, rows included, in seconds. When a
    /// frame takes far longer than this, something else held it up.
    var slowestLayout: Double = 0

    override func layoutSubviews() {
        let start = CACurrentMediaTime()
        movedByLayout += movement { super.layoutSubviews() }
        slowestLayout = max(slowestLayout, CACurrentMediaTime() - start)
        let rows = indexPathsForVisibleItems.map(\.item)
        let layout = collectionViewLayout as? MessageListLayout
        layout?.shownRows = rows.min().flatMap { first in rows.max().map { first...$0 } }
    }

    /// How far the layout has moved the rows since this was last asked.
    func takeMovementByLayout() -> CGFloat {
        defer { movedByLayout = 0 }
        return movedByLayout
    }

    /// How far a change moves the rows, seen on the one nearest the middle that is there before and
    /// after it. Without one there is nothing to see it on, and it counts as none.
    func movement(by change: () -> Void) -> CGFloat {
        let before = places
        change()
        let after = places
        let middle = bounds.height / 2
        let moves = before.compactMap { number, top in
            after[number].map { (fromMiddle: abs(top - middle), distance: $0 - top) }
        }
        return moves.min { $0.fromMiddle < $1.fromMiddle }?.distance ?? 0
    }

    /// The upper edge of each row on the screen, by its message's number.
    private var places: [Int: CGFloat] {
        var places: [Int: CGFloat] = [:]
        for case let cell as MessageCell in subviews where !cell.isHidden {
            if let number = cell.number { places[number] = cell.frame.minY - contentOffset.y }
        }
        return places
    }
}
