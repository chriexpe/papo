//! What the list of messages asks for row by row: the cells, a height until they are measured, and
//! where a new one comes from. Which rows there are, and when they change, is
//! `MessageListController`'s.

import ChatLayout
import PapoModel
import SwiftUI
import UIKit

final class MessageListRows: NSObject {
    /// Only until a row was on the screen once. No guess would hold for pictures and for text.
    private static let guessedHeight: CGFloat = 100

    var all: [ListRow]
    /// Rows that slide in from below with the changes under way.
    var arriving: ClosedRange<Int>?
    /// A cell's row has another height than before.
    var resized: () -> Void = {}

    private let makeRow: (ListRow) -> MessageListRow

    init(_ rows: [ListRow], makeRow: @escaping (ListRow) -> MessageListRow) {
        all = rows
        self.makeRow = makeRow
    }

    /// Nil for another kind of row.
    func message(at path: IndexPath) -> MessageRow? {
        all.indices.contains(path.item) ? all[path.item].row.message : nil
    }
}

extension MessageListRows: UICollectionViewDataSource, ChatLayoutDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int)
        -> Int
    {
        all.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath)
        -> UICollectionViewCell
    {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MessageCell.reuseIdentifier, for: indexPath)
        let row = all[indexPath.item]
        (cell as? MessageCell)?.show(
            makeRow(row), id: row.row.id,
            shapeInsets: MessageListRow.shapeInsets(continuesGroup: row.continuesGroup),
            showsNewLine: row.showsNewLine
        ) { [weak self] in
            self?.resized()
        }
        return cell
    }

    func sizeForItem(_ chatLayout: CollectionViewChatLayout, at indexPath: IndexPath) -> ItemSize {
        .estimated(
            CGSize(width: chatLayout.collectionView?.bounds.width ?? 0, height: Self.guessedHeight))
    }

    /// A new message comes up from below together with the others. ChatLayout would let it appear at
    /// its place, over the message that still has to leave there. Several come from below the screen,
    /// because the first is asked for before the others are measured.
    func initialLayoutAttributesForInsertedItem(
        _ chatLayout: CollectionViewChatLayout, at indexPath: IndexPath,
        modifying attributes: ChatLayoutAttributes, on state: InitialAttributesRequestType
    ) {
        guard let arriving, arriving.contains(indexPath.item) else { return }
        attributes.frame.origin.y +=
            arriving.count == 1 ? attributes.frame.height : chatLayout.visibleBounds.height
    }
}
