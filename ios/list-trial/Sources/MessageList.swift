//! The message list that is on trial: a UIKit collection view with SwiftUI rows, laid out by
//! ChatLayout, the newest message last.
//!
//! The layout keeps the rows in place when others change. This controller alone sends the list
//! somewhere, and never while a finger or its momentum moves it.

import ChatLayout
import SwiftUI
import UIKit

/// The list has to go on behind the bars, so it is told what they cover.
struct MessageList: UIViewControllerRepresentable {
    let trial: Trial
    let covered: Covered

    func makeUIViewController(context: Context) -> MessageListController {
        let list = MessageListController(
            trial.messages, at: trial.scenario.opening, evenGuess: trial.evenGuess)
        trial.list = list
        return list
    }

    func updateUIViewController(_ list: MessageListController, context: Context) {
        list.covered = covered
    }
}

/// What the bars and the keyboard cover of the list, in points.
struct Covered: Equatable {
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    /// The same while a change is still on its way: SwiftUI moves the composer in steps.
    var bottomNow: CGFloat = 0
}

final class MessageListController: UIViewController {
    let list: WatchedList
    private let layout: CollectionViewChatLayout
    private(set) var messages: [Message]
    private let opening: Place
    private let evenGuess: CGFloat?
    private var isPlaced = false
    /// The page has come in. Until then the list belongs at its opening place, whatever changes.
    private(set) var hasArrived = false
    private(set) var isMenuOpen = false
    /// How fast the finger last let go of the list, in points a second.
    private(set) var releaseSpeed: CGFloat = 0
    /// Where the list was sent last. It rounds to pixels, and the many small steps of a keyboard
    /// would add that up.
    private var exactOffset: CGFloat = 0

    var covered = Covered() {
        didSet {
            // In the layout pass of the same frame, so that rows and composer are drawn together.
            if covered != oldValue { viewIfLoaded?.setNeedsLayout() }
        }
    }

    init(_ messages: [Message], at opening: Place, evenGuess: CGFloat?) {
        let layout = CollectionViewChatLayout()
        self.layout = layout
        list = WatchedList(frame: .zero, collectionViewLayout: layout)
        self.messages = messages
        self.opening = opening
        self.evenGuess = evenGuess
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        layout.delegate = self
        layout.settings.additionalInsets.bottom = Room.belowNewest
        layout.keepContentOffsetAtBottomOnBatchUpdates = true
        list.register(
            MessageCell.self, forCellWithReuseIdentifier: MessageCell.reuseIdentifier)
        list.delegate = self
        list.contentInsetAdjustmentBehavior = .never
        // A row changes its height only when it is reconfigured. ChatLayout calls the other way an
        // experiment, and refuses a height that a row takes by itself.
        list.selfSizingInvalidation = .disabled
        // As in ChatLayout's own example.
        list.isPrefetchingEnabled = false
        list.keyboardDismissMode = .interactive
        list.backgroundColor = .systemBackground
        list.accessibilityIdentifier = "messages"
        view.addSubview(list)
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
    }

    // MARK: - Where the list is

    /// Brings the list in line with its size and with what covers it.
    private func settle() {
        guard view.window != nil, view.bounds.height > 0, covered.top > 0 else { return }
        UIView.performWithoutAnimation {
            let isResized = list.frame != view.bounds
            if isResized { list.frame = view.bounds }
            let insets = UIEdgeInsets(
                top: covered.top, left: 0, bottom: hasArrived ? covered.bottomNow : covered.bottom,
                right: 0)
            if !isPlaced {
                isPlaced = true
                cover(insets)
                // Only now, so that no row is made for a place where the list does not open.
                list.dataSource = self
                go(to: opening)
            } else if isResized || insets != list.contentInset {
                follow(insets)
            }
        }
    }

    private func cover(_ insets: UIEdgeInsets) {
        list.contentInset = insets
        list.verticalScrollIndicatorInsets = insets
    }

    /// The rows go along with the composer, also while older ones are read.
    private func follow(_ insets: UIEdgeInsets) {
        let growth = insets.bottom - list.contentInset.bottom
        let start =
            abs(exactOffset - list.contentOffset.y) < 1 ? exactOffset : list.contentOffset.y
        cover(insets)
        guard hasArrived else { return go(to: opening) }
        guard !isMoving else { return }
        exactOffset = max(-insets.top, min(start + growth, end))
        list.contentOffset.y = exactOffset
    }

    /// At once and without the way there. ChatLayout measures the rows of that place in this call,
    /// and gives up all the cells there were.
    func go(to place: Place) {
        let target =
            switch place {
            case .newest:
                ChatLayoutPositionSnapshot(indexPath: path(at: messages.count - 1), edge: .bottom)
            case .message(let number, let below):
                ChatLayoutPositionSnapshot(
                    indexPath: path(at: number - messages[0].number), edge: .top, offset: below)
            }
        UIView.performWithoutAnimation { layout.restoreContentOffset(with: target) }
        exactOffset = list.contentOffset.y
    }

    private var end: CGFloat {
        layout.collectionViewContentSize.height + list.contentInset.bottom - list.bounds.height
    }

    /// About a line of text from the end still counts as there.
    private var isAtNewest: Bool { end - list.contentOffset.y <= 40 }

    /// How far the list can still go up, in points.
    var roomAbove: CGFloat { list.contentOffset.y + list.contentInset.top }

    /// How far UIKit's slowing down lets a list go on that was let go at that speed, in points: the
    /// sum of what is left of the speed in each millisecond.
    var flingDistance: CGFloat {
        let rate = list.decelerationRate.rawValue
        return releaseSpeed / 1000 * rate / (1 - rate)
    }

    var isHeld: Bool { list.isTracking || list.isDragging }

    private var isMoving: Bool { isHeld || list.isDecelerating }

    // MARK: - What changes in it

    /// A hundred older messages above the others. Returns how far that moved the rows within this
    /// call, where no fling can have a part in it.
    func insertOlder() -> CGFloat {
        let first = messages[0].number
        let older = (first - 100..<first).map(Message.init(number:))
        let moved = list.movement {
            update(isAnimated: false) { [self] in
                messages.insert(contentsOf: older, at: 0)
                list.insertItems(at: older.indices.map(path(at:)))
            }
        }
        // It is judged by what this returns, and only by that.
        _ = list.takeMovementByLayout()
        return moved
    }

    /// The list follows a new message only from the end, and not under an open menu.
    func append() {
        let follows = isAtNewest && !isMenuOpen
        // With this on, a row right below the last visible one pushes the others up, whoever reads
        // them.
        layout.keepContentOffsetAtBottomOnBatchUpdates = follows
        update(isAnimated: follows) { [self] in
            messages.append(Message(number: messages[messages.count - 1].number + 1))
            list.insertItems(at: [path(at: messages.count - 1)])
        }
    }

    /// Two rows get taller: the one that is hidden by the title but still has its cell, and the one
    /// above it, which has none and is measured only when it comes back.
    func addCardsAbove() {
        guard let first = list.indexPathsForVisibleItems.min(), first.item > 0 else { return }
        let paths = [path(at: first.item - 1), first]
        update(isAnimated: false) { [self] in
            for path in paths { messages[path.item].hasCard = true }
            list.reconfigureItems(at: paths)
            // UIKit does not tell a layout of this.
            layout.reconfigureItems(at: paths)
        }
    }

    private func update(isAnimated: Bool, _ change: @escaping () -> Void) {
        guard !isAnimated else { return batch(change) }
        UIView.performWithoutAnimation {
            batch(change)
            // Or new rows could be drawn for a frame at the height that was guessed for them.
            list.layoutIfNeeded()
        }
    }

    private func batch(_ change: @escaping () -> Void) {
        list.performBatchUpdates(change) { [weak self] _ in
            self?.layout.keepContentOffsetAtBottomOnBatchUpdates = true
        }
    }

    /// How many rows on the screen have another height than their message needs.
    var wrongHeights: Int {
        list.indexPathsForVisibleItems.count { path in
            guard let cell = list.cellForItem(at: path) else { return false }
            let height = MessageCell.height(
                of: messages[path.item], atWidth: list.bounds.width)
            return abs(cell.bounds.height - height) > Verdict.tolerance
        }
    }

    func closeMenu() { list.contextMenuInteraction?.dismissMenu() }

    private func path(at index: Int) -> IndexPath { IndexPath(item: index, section: 0) }
}

extension MessageListController: UICollectionViewDataSource, ChatLayoutDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int)
        -> Int
    {
        messages.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath)
        -> UICollectionViewCell
    {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: MessageCell.reuseIdentifier, for: indexPath)
        (cell as? MessageCell)?.show(messages[indexPath.item])
        return cell
    }

    func sizeForItem(_ chatLayout: CollectionViewChatLayout, at indexPath: IndexPath) -> ItemSize {
        let height = evenGuess ?? messages[indexPath.item].roughHeight
        return .estimated(CGSize(width: list.bounds.width, height: height))
    }
}

extension MessageListController: UICollectionViewDelegate {
    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView, withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        // UIKit counts in points a millisecond.
        releaseSpeed = abs(velocity.y) * 1000
    }

    /// UIKit's own hold menu: with SwiftUI's, the list would not know that one is open.
    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !paths.isEmpty else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [
                UIAction(title: "Reply") { _ in },
                UIAction(title: "Copy text") { _ in },
            ])
        }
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
