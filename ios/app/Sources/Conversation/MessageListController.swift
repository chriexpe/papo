//! The list of messages: a UIKit collection view with SwiftUI rows, the newest message last.
//!
//! The layout keeps the rows in place when others change. This controller alone sends the list
//! somewhere, and never while a finger moves it. One thing happens after another: a new image waits
//! until the one before is drawn, and a jump until the newest image is.

import ChatLayout
import PapoModel
import SwiftUI
import UIKit

final class MessageListController: UIViewController {
    /// Above the first message ever, so that nothing has to stay under what the title unfolds.
    private static let roomAboveRows: CGFloat = 54
    private static let roomBelowRows: CGFloat = 8
    /// Only until a row was on the screen once. No guess would hold for pictures and for text.
    private static let guessedHeight: CGFloat = 100

    private let makeRow: (ListRow) -> MessageListRow
    private let answers: MessageList.Answers
    private let opening: ListPlace
    private let followsNewest: Bool

    private let layout = MessageListLayout()
    private let list: MessageCollection

    private var content: MessageList.Content
    private var rows: [ListRow]
    /// Rows that slide in from below with the changes under way.
    private var arriving: ClosedRange<Int>?

    /// What comes once the list is free, in this order.
    private var nextContent: MessageList.Content?
    private var nextMove: ListPlace?
    private var needsNewHeights = false

    /// The changes that were begun and have not come to rest.
    private var changesUnderWay = 0
    private var isPlaced = false
    /// The page has come in. Until then the list belongs at its opening place, whatever changes.
    private var hasArrived = false
    /// A finger moves the list. Its momentum does not count.
    private var isDragged = false
    private var isMenuOpen = false

    private var isLookDue = false
    private var reported: Report?
    private lazy var cover = CoverWatch(of: self, changed: answers.obscured)

    /// Where the list was sent last.
    var move: ListMove? {
        didSet {
            guard let move, move != oldValue else { return }
            nextMove = move.place
            advance()
        }
    }

    var covered = MessageList.Covered() {
        didSet { if covered != oldValue { viewIfLoaded?.setNeedsLayout() } }
    }

    /// What was told last.
    private struct Report: Equatable {
        let revision: Int
        let shown: ShownRows
        let atEnd: Bool
    }

    init(
        _ content: MessageList.Content, opening: ListPlace, followsNewest: Bool,
        move: ListMove?, answers: MessageList.Answers,
        makeRow: @escaping (ListRow) -> MessageListRow
    ) {
        self.content = content
        rows = content.rows
        self.opening = opening
        self.followsNewest = followsNewest
        self.move = move
        self.answers = answers
        self.makeRow = makeRow
        list = MessageCollection(layout: layout)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        layout.delegate = self
        layout.settings.additionalInsets.top = Self.roomAboveRows
        layout.settings.additionalInsets.bottom = Self.roomBelowRows
        layout.keepContentOffsetAtBottomOnBatchUpdates = true
        // A short conversation stands on the composer.
        layout.keepContentAtBottomOfVisibleArea = true
        list.delegate = self
        list.didLayOut = { [weak self] in self?.lookSoon() }
        view.addSubview(list)
        registerForTraitChanges([
            UITraitPreferredContentSizeCategory.self, UITraitLegibilityWeight.self,
        ]) { (self: Self, _: UITraitCollection) in
            self.needsNewHeights = true
            self.lookSoon()
        }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        settle()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasArrived = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        settle()
        // Rows can also come out from under the title while the list stays as it is.
        lookSoon()
    }

    // MARK: - Where the list is

    /// Brings the list in line with its size and with what covers it.
    private func settle() {
        guard view.window != nil, view.bounds.height > 0, covered.top > 0 else { return }
        UIView.performWithoutAnimation {
            let isResized = list.frame != view.bounds
            if isResized { list.frame = view.bounds }
            let insets = UIEdgeInsets(
                top: covered.top, left: 0, bottom: covered.bottom, right: 0)
            guard isResized || insets != list.contentInset || !isPlaced else { return }
            // The whole list goes along with the composer, so this moves no row: it only leaves
            // room to scroll the first one out from under the title.
            list.contentInset = insets
            list.verticalScrollIndicatorInsets = insets
            guard !hasArrived || !isPlaced else { return }
            // Only now, so that no row is made for a place where the list does not open.
            if !isPlaced { list.dataSource = self }
            isPlaced = true
            place(at: openingPlace)
        }
    }

    /// The end, when the message that the list should open at is gone.
    private var openingPlace: ListPlace {
        if case .message(let id) = opening, index(of: id) == nil { .newest } else { opening }
    }

    /// At once and without the way there. ChatLayout measures the rows of that place in this call,
    /// and gives up all the cells there were. A message that is not in the list leads nowhere.
    private func place(at place: ListPlace) {
        let target: ChatLayoutPositionSnapshot
        switch place {
        case .newest:
            guard !rows.isEmpty else { return }
            target = ChatLayoutPositionSnapshot(indexPath: path(at: rows.count - 1), edge: .bottom)
        case .message(let id):
            guard let index = index(of: id) else { return }
            target = ChatLayoutPositionSnapshot(
                indexPath: path(at: index), edge: .top,
                // ChatLayout counts from below the room above the rows.
                offset: covered.unfolded - Self.roomAboveRows)
        }
        list.stopScrollingAndZooming()
        UIView.performWithoutAnimation { layout.restoreContentOffset(with: target) }
    }

    /// Whether the last row shows to its lower edge.
    private var isAtEnd: Bool {
        let fits = layout.collectionViewContentSize.height <= layout.visibleBounds.height
        return fits || layout.hiddenBelow <= Self.roomBelowRows
    }

    /// Whether new messages push the others up, instead of staying below what shows.
    private var isFollowing: Bool { isAtEnd && followsNewest && !isMenuOpen }

    // MARK: - What comes next

    func show(_ content: MessageList.Content) {
        guard content != nextContent ?? self.content else { return }
        nextContent = content
        advance()
    }

    private func advance() {
        guard isPlaced, changesUnderWay == 0, !isDragged else { return }
        if let next = nextContent {
            nextContent = nil
            draw(next)
        } else if let place = nextMove {
            nextMove = nil
            self.place(at: place)
            // What shows there is told in any case, also when it is what showed before.
            reported = nil
            lookSoon()
        } else {
            fitRows()
        }
    }

    private func draw(_ next: MessageList.Content) {
        let wasAtEnd = isAtEnd
        let newRows = next.rows
        content = next
        lookSoon()
        guard let changes = ListChanges(from: rows, to: newRows, visible: shownRows.rows) else {
            rows = newRows
            UIView.performWithoutAnimation { list.reloadData() }
            return place(at: wasAtEnd && followsNewest ? .newest : openingPlace)
        }
        carryOut(changes)
    }

    private func carryOut(_ changes: ListChanges) {
        let follows = isFollowing
        let isCalm = !list.isDecelerating && !UIAccessibility.isReduceMotionEnabled
        // Held until all steps are made, or the first to come to rest would let the next image in.
        changesUnderWay += 1
        for step in changes.steps {
            let slidesIn = follows && isCalm && step.isArrival
            change(step, keepsEnd: step.isAboveReader || follows, slidesIn: slidesIn)
            if follows, !slidesIn { returnToEnd() }
        }
        finishChange()
    }

    /// A row that comes in without an animation is measured only after the change, and ChatLayout
    /// then follows it no further than the height guessed for it. The rest of a higher one, as an
    /// answer that the server just took, would stay behind the composer.
    private func returnToEnd() {
        guard !isAtEnd, !list.isDecelerating else { return }
        UIView.performWithoutAnimation { list.contentOffset.y += layout.hiddenBelow }
    }

    /// `keepsEnd` holds the lowest row that shows by its lower edge and follows new ones below it.
    /// Otherwise the list stays where it is.
    private func change(_ step: ListChanges.Step, keepsEnd: Bool, slidesIn: Bool) {
        layout.keepContentOffsetAtBottomOnBatchUpdates = keepsEnd
        layout.lastRowKept = keepsEnd ? nil : step.kept
        arriving = slidesIn ? step.kept + 1...step.rows.count - 1 : nil
        changesUnderWay += 1
        let make = { [self] in
            list.performBatchUpdates { [self] in
                rows = step.rows
                let redrawn = step.redrawn.map(path(at:))
                list.reconfigureItems(at: redrawn)
                // UIKit does not tell a layout of this.
                layout.reconfigureItems(at: redrawn)
                list.deleteItems(at: step.removed.map(path(at:)))
                list.insertItems(at: step.inserted.map(path(at:)))
            } completion: { [weak self] _ in
                self?.finishChange()
            }
        }
        guard !slidesIn else { return make() }
        UIView.performWithoutAnimation {
            make()
            // Or new rows could be drawn for a frame at the height that was guessed for them.
            list.layoutIfNeeded()
        }
    }

    private func finishChange() {
        changesUnderWay -= 1
        guard changesUnderWay == 0 else { return }
        layout.keepContentOffsetAtBottomOnBatchUpdates = true
        lookSoon()
    }

    /// Gives rows that no longer fit their cells the height they need.
    private func fitRows() {
        let cells = list.visibleCells.compactMap { $0 as? MessageCell }
        let grown = cells.filter { $0.needsOtherHeight() }.compactMap(list.indexPath(for:))
        let unfit = needsNewHeights ? Array(rows.indices) : grown.map(\.item)
        needsNewHeights = false
        guard !unfit.isEmpty else { return }
        carryOut(ListChanges(fitting: unfit, in: rows, visible: shownRows.rows))
    }

    // MARK: - What it shows

    /// After the layout that is going on now, which may be part of SwiftUI's: nobody can be told
    /// anything in the middle of that.
    private func lookSoon() {
        guard !isLookDue else { return }
        isLookDue = true
        Task { [weak self] in
            self?.isLookDue = false
            self?.look()
        }
    }

    private func look() {
        guard isPlaced, view.window != nil else { return }
        advance()
        // Before anything else is told, so that nothing counts as read under a sheet.
        cover.look()
        // A place that the list is about to leave would count as where the reader scrolled from.
        guard changesUnderWay == 0, nextMove == nil else { return }
        let report = Report(
            revision: content.image.revision, shown: shownRows, atEnd: isAtEnd)
        guard report != reported else { return }
        reported = report
        answers.drew(content.image, report.shown, report.atEnd)
    }

    private var shownRows: ShownRows {
        let visible = layout.visibleBounds
        let places = (layout.layoutAttributesForElements(in: visible) ?? [])
            .filter { rows.indices.contains($0.indexPath.item) }
            .sorted { $0.indexPath < $1.indexPath }
            .map { row in
                RowPlace(
                    index: row.indexPath.item, id: rows[row.indexPath.item].row.id,
                    top: row.frame.minY, bottom: row.frame.maxY)
            }
        return ShownRows(
            of: places, visible: visible.minY..<max(visible.minY, visible.maxY),
            covered: covered.unfolded)
    }

    private func index(of messageId: String) -> Int? {
        rows.firstIndex { $0.row.id == .message(messageId) }
    }

    private func path(at index: Int) -> IndexPath { IndexPath(item: index, section: 0) }
}

extension MessageListController: UICollectionViewDataSource, ChatLayoutDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int)
        -> Int
    {
        rows.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath)
        -> UICollectionViewCell
    {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MessageCell.reuseIdentifier, for: indexPath)
        let row = rows[indexPath.item]
        (cell as? MessageCell)?.show(makeRow(row), id: row.row.id) { [weak self] in
            self?.lookSoon()
        }
        return cell
    }

    func sizeForItem(_ chatLayout: CollectionViewChatLayout, at indexPath: IndexPath) -> ItemSize {
        .estimated(CGSize(width: list.bounds.width, height: Self.guessedHeight))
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

extension MessageListController: UICollectionViewDelegate {
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isDragged = true
        answers.movedByHand()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        isDragged = false
        lookSoon()
    }

    /// UIKit's own hold menu: with SwiftUI's, the list would not know that one is open.
    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let path = paths.first, rows.indices.contains(path.item),
            let menu = answers.menu(rows[path.item].row)
        else { return nil }
        let configuration = UIContextMenuConfiguration(actionProvider: { _ in menu })
        configuration.preferredMenuElementOrder = .fixed
        return configuration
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
