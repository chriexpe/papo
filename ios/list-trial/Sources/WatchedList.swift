//! A collection view that notices when its own layout moves the rows on the screen. A finger or its
//! momentum sets the offset before the layout runs, so neither has a part in that, and no frame has
//! to come in time for it.

import UIKit

final class WatchedList: UICollectionView {
    /// Since it was last taken, in points, down being positive.
    private var movedByLayout: CGFloat = 0

    override func layoutSubviews() {
        movedByLayout += movement { super.layoutSubviews() }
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
