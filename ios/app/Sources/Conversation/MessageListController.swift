//! The list of messages: a UIKit collection view with SwiftUI rows, the newest message last.
//!
//! The layout keeps the rows in place when others change. This controller alone sends the list
//! somewhere, and never while a finger moves it. One thing happens after another: a new image waits
//! until the one before is drawn and the list is where it glides to, and a jump until the newest image
//! is drawn.

import ChatLayout
import PapoFFI
import PapoModel
import SwiftUI
import UIKit

final class MessageListController: UIViewController {
    /// Above the first message ever, so that nothing has to stay under what the title unfolds.
    private static let roomAboveRows: CGFloat = 54
    private static let roomBelowRows: CGFloat = 8

    private let answers: MessageList.Answers
    private let opening: ListPlace
    private let followsNewest: Bool

    private let layout = MessageListLayout()
    private let list: MessageCollection

    private var content: MessageList.Content
    /// The rows as they are drawn, or on their way there.
    private let drawn: MessageListRows
    private var rows: [ListRow] { drawn.all }

    /// What comes once the list is free, in this order.
    private var nextContent: MessageList.Content?
    private var nextMove: ListPlace?
    private var needsNewHeights = false

    /// The changes that were begun and have not come to rest.
    private var changesUnderWay = 0
    /// The list was at its end when they began and has to be there afterwards.
    private var endsAtEnd = false
    private var isPlaced = false
    /// The page has come in. Until then the list belongs at its opening place, whatever changes.
    private var hasArrived = false

    private var isLookDue = false
    private var reported: Report?
    private lazy var cover = CoverWatch(of: self, changed: answers.obscured)
    private var taps: TapWatch?
    private let touches: MessageListTouches
    private let swipes: SwipeToReply
    private let motion: ListMotion
    private lazy var glide = ListGlide(of: list)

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
        move: ListMove?, answers: MessageList.Answers, swipes: SwipeToReply, motion: ListMotion,
        makeRow: @escaping (ListRow) -> MessageListRow
    ) {
        self.content = content
        drawn = MessageListRows(content.rows, makeRow: makeRow)
        self.opening = opening
        self.followsNewest = followsNewest
        self.move = move
        self.answers = answers
        touches = MessageListTouches(on: drawn, menu: answers.menu)
        self.swipes = swipes
        self.motion = motion
        list = MessageCollection(layout: layout)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        layout.delegate = drawn
        layout.settings.additionalInsets.top = Self.roomAboveRows
        layout.settings.additionalInsets.bottom = Self.roomBelowRows
        layout.keepContentOffsetAtBottomOnBatchUpdates = true
        // A short conversation stands on the composer.
        layout.keepContentAtBottomOfVisibleArea = true
        drawn.resized = { [weak self] in self?.lookSoon() }
        list.delegate = touches
        list.didLayOut = { [weak self] in self?.lookSoon() }
        view.addSubview(list)
        taps = TapWatch(on: list, tapped: answers.tapped)
        glide.ended = { [weak self] byHand in
            if byHand { self?.answers.movedByHand() }
            self?.lookSoon()
        }
        touches.dragBegan = { [weak self] in
            self?.glide.stop()
            self?.endsAtEnd = false
            self?.answers.movedByHand()
        }
        touches.dragEnded = { [weak self] in self?.lookSoon() }
        swipes.start(on: list, of: self, messageAt: drawn.message(at:))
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
        // What came while the list was in no window waits until now.
        lookSoon()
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
            let goal = glide.stop()
            guard !hasArrived || !isPlaced || goal != nil else { return }
            // Only now, so that no row is made for a place where the list does not open.
            if !isPlaced { list.dataSource = drawn }
            isPlaced = true
            place(at: goal ?? openingPlace)
        }
    }

    /// The end, when the message that the list should open at is gone.
    private var openingPlace: ListPlace {
        if let id = opening.messageId, index(of: id) == nil { .newest } else { opening }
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
            target = top(ofRow: index, at: covered.unfolded)
        case .left(let position):
            guard let index = index(of: position.messageId) else { return }
            target = top(ofRow: index, at: CGFloat(position.offsetUnits))
        }
        list.stopScrollingAndZooming()
        UIView.performWithoutAnimation { layout.restoreContentOffset(with: target) }
    }

    /// `depth` is counted from where the list begins to show.
    private func top(ofRow index: Int, at depth: CGFloat) -> ChatLayoutPositionSnapshot {
        ChatLayoutPositionSnapshot(
            indexPath: path(at: index), edge: .top,
            // ChatLayout counts from below the room above the rows.
            offset: depth - Self.roomAboveRows)
    }

    /// As `place(at:)`, but shows the end of the way there where it can.
    private func go(to place: ListPlace) {
        let row = if let id = place.messageId { index(of: id) } else { rows.indices.last }
        let glides = hasArrived && !UIAccessibility.isReduceMotionEnabled
        let start = glides ? glide.start : nil
        self.place(at: place)
        if let start, let row { glide.begin(from: start, to: place, showing: path(at: row)) }
    }

    /// Whether the last row shows to its lower edge.
    private var isAtEnd: Bool {
        let fits = layout.collectionViewContentSize.height <= layout.visibleBounds.height
        return fits || list.hiddenBelow <= Self.roomBelowRows
    }

    /// Whether new messages push the others up, instead of staying below what shows.
    private var isFollowing: Bool { isAtEnd && followsNewest && !touches.isMenuOpen }

    // MARK: - What comes next

    func show(_ content: MessageList.Content) {
        guard content != nextContent ?? self.content else { return }
        nextContent = content
        advance()
    }

    private func advance() {
        guard isPlaced, view.window != nil, changesUnderWay == 0, !touches.isDragging else {
            return
        }
        // Another jump goes on from where the list is. A new image waits until it is there.
        if nextMove != nil { glide.stop() }
        guard !glide.isUnderWay else { return }
        if let next = nextContent {
            nextContent = nil
            draw(next)
        } else if let place = nextMove {
            nextMove = nil
            go(to: place)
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
            drawn.all = newRows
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
        endsAtEnd = follows
        for step in changes.steps {
            let slidesIn = follows && isCalm && step.isArrival
            change(step, keepsEnd: step.isAboveReader || follows, slidesIn: slidesIn)
            // Now, or it would show elsewhere for a frame. What slides in is on its way there.
            if follows, !slidesIn { list.reachEnd() }
        }
        finishChange()
    }

    /// `keepsEnd` holds the lowest row that shows by its lower edge and follows new ones below it.
    /// Otherwise the list stays where it is.
    private func change(_ step: ListChanges.Step, keepsEnd: Bool, slidesIn: Bool) {
        layout.keepContentOffsetAtBottomOnBatchUpdates = keepsEnd
        layout.lastRowKept = keepsEnd ? nil : step.kept
        drawn.arriving = slidesIn ? step.kept + 1...step.rows.count - 1 : nil
        changesUnderWay += 1
        let make = { [self] in
            list.performBatchUpdates { [self] in
                drawn.all = step.rows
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
        if endsAtEnd { list.reachEnd() }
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
        motion.listMoved(
            inFlight: list.isDragging || list.isDecelerating || glide.isUnderWay,
            showing: list.convert(layout.visibleBounds, to: nil))
        // Before anything else is told, so that nothing counts as read under a sheet.
        cover.look()
        // A place that the list is about to leave would count as where the reader scrolled from, and
        // what goes by on the way as read.
        guard changesUnderWay == 0, nextMove == nil, !glide.isUnderWay else { return }
        let places = shownPlaces
        let report = Report(
            revision: content.image.revision, shown: shownRows(of: places), atEnd: isAtEnd)
        if report != reported {
            reported = report
            answers.drew(content.image, report.shown, report.atEnd, move)
        }
        answers.stands(
            FfiReadingPosition(of: places, visible: visible, coveredAbove: covered.unfolded), move)
    }

    private var visible: Range<Double> {
        let visible = layout.visibleBounds
        return visible.minY..<max(visible.minY, visible.maxY)
    }

    private var shownPlaces: [RowPlace] {
        (layout.layoutAttributesForElements(in: layout.visibleBounds) ?? [])
            .filter { rows.indices.contains($0.indexPath.item) }
            .sorted { $0.indexPath < $1.indexPath }
            .map { row in
                RowPlace(
                    index: row.indexPath.item, id: rows[row.indexPath.item].row.id,
                    top: row.frame.minY, bottom: row.frame.maxY)
            }
    }

    private var shownRows: ShownRows { shownRows(of: shownPlaces) }

    private func shownRows(of places: [RowPlace]) -> ShownRows {
        ShownRows(
            of: places, visible: visible, coveredAbove: covered.unfolded,
            coveredBelow: covered.offered)
    }

    private func index(of messageId: String) -> Int? {
        rows.firstIndex { $0.row.id == .message(messageId) }
    }

    private func path(at index: Int) -> IndexPath { IndexPath(item: index, section: 0) }
}
