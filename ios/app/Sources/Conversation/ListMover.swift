//! Moves the list of messages, and is the only thing that does. `ListAnchor` says where the list
//! belongs; this measures the `UIScrollView` underneath once a frame, puts it there, and reports
//! what shows and whether something was presented over it.
//!
//! SwiftUI's own ways to hold a scroll view at its end go past it when the keyboard or a bar changes
//! the insets, and pull against the finger (iOS 26 and 27).

import PapoModel
import SwiftUI

@Observable final class ListMover {
    /// Above the first message ever, so that nothing has to stay under what the title unfolds.
    static let roomAboveRows: CGFloat = 54

    /// The rows on screen. New ones wait here while a finger or momentum moves the list, which then
    /// must not be put right.
    private(set) var drawn: TimelineImage

    /// How much lies over the upper end of the rows, below the room that the bar keeps free.
    var covered: CGFloat {
        get { anchor.covered }
        set { anchor.covered = newValue }
    }
    @ObservationIgnored var reducesMotion = false

    @ObservationIgnored private var waiting: TimelineImage?
    /// Also of rows that are gone. One that is back before SwiftUI drew the list without it, as a
    /// loading row may be, is still the same view there, and its height is not told again.
    @ObservationIgnored private var heights: [TimelineRowID: Double] = [:]
    @ObservationIgnored private var unmeasured: Set<TimelineRowID>
    @ObservationIgnored private var rows: MeasuredRows
    @ObservationIgnored private var anchor: ListAnchor
    @ObservationIgnored private var wasDragged = false
    /// Nil until it was told.
    @ObservationIgnored private var isObscured: Bool?
    @ObservationIgnored private var reported: Report?
    @ObservationIgnored private let answers: MessageList.Answers

    /// The view behind the rows, while they are in a window.
    @ObservationIgnored fileprivate weak var finder: ListFinder.Finder?

    /// What was told last.
    private struct Report: Equatable {
        let revision: Int
        let shown: ShownRows
        let atEnd: Bool
    }

    init(
        _ image: TimelineImage, opening: ListPlace, followsNewest: Bool, covered: CGFloat,
        answers: MessageList.Answers
    ) {
        drawn = image
        rows = MeasuredRows(ids: image.rows.map(\.id), heights: image.rows.map { _ in nil })
        unmeasured = Set(rows.ids)
        anchor = ListAnchor(opening: opening, followsNewest: followsNewest)
        anchor.covered = covered
        self.answers = answers
    }

    // MARK: What the list tells

    func show(_ image: TimelineImage) {
        if finder?.list?.motion == .still {
            draw(image)
        } else {
            waiting = image
        }
    }

    func go(to place: ListPlace) {
        anchor.go(to: place)
        // What shows there is told in any case, also when it is what showed before.
        reported = nil
    }

    func measured(_ id: TimelineRowID, _ height: CGFloat) {
        heights[id] = height
        unmeasured.remove(id)
        guard unmeasured.isEmpty else { return }
        measureRows()
        // Before this frame is drawn, so that older rows come in above without being seen to.
        place(after: 0)
    }

    private func draw(_ image: TimelineImage) {
        waiting = nil
        drawn = image
        unmeasured = Set(image.rows.map(\.id)).subtracting(heights.keys)
        measureRows()
    }

    private func measureRows() {
        let ids = drawn.rows.map(\.id)
        rows = MeasuredRows(ids: ids, heights: ids.map { heights[$0] })
    }

    // MARK: Once a frame

    /// The page is still coming in, and layout happens before the frame is drawn: the list is never
    /// seen out of place. Nothing is told here, since that would change views in the middle of it.
    fileprivate func placeDuringLayout() {
        if anchor.isOpening { place(after: 0) }
    }

    /// `seconds` is the time since the frame before.
    fileprivate func look(after seconds: Double) {
        guard let finder, let list = finder.list, list.bounds.height > 0 else { return }
        if finder.isObscured != isObscured {
            isObscured = finder.isObscured
            answers.obscured(finder.isObscured)
        }
        if list.motion == .still, let waiting { draw(waiting) }
        let isDragged = list.isTracking && list.isDragging
        if isDragged, !wasDragged { answers.movedByHand() }
        wasDragged = isDragged
        place(after: seconds)
        report(finder.room(in: list), at: list.contentOffset.y)
    }

    private func place(after seconds: Double) {
        guard let finder, let list = finder.list, list.bounds.height > 0 else { return }
        let motion = list.motion
        let next = anchor.offset(
            after: seconds, from: list.contentOffset.y, motion, in: finder.room(in: list), rows,
            atOnce: reducesMotion)
        guard let next else { return }
        if motion == .byItself { list.stopScrollingAndZooming() }
        list.contentOffset.y = next
    }

    private func report(_ room: ListRoom, at offset: Double) {
        guard anchor.hasOpened, !anchor.isTravelling, rows.isComplete else { return }
        let report = Report(
            revision: drawn.revision,
            shown: ShownRows(of: rows, visible: room.visible(at: offset), covered: covered),
            atEnd: anchor.isAtEnd(at: offset, in: room))
        guard report != reported else { return }
        reported = report
        answers.drew(drawn, report.shown, report.atEnd)
    }
}

/// Goes behind the rows, inside the scroll view, and finds it from there.
struct ListFinder: UIViewRepresentable {
    let mover: ListMover

    func makeUIView(context: Context) -> Finder {
        let finder = Finder(mover: mover)
        finder.isUserInteractionEnabled = false
        return finder
    }

    func updateUIView(_ finder: Finder, context: Context) {}

    final class Finder: UIView {
        fileprivate private(set) weak var list: UIScrollView?
        private let mover: ListMover
        private var frames: CADisplayLink?
        private var lastFrame: CFTimeInterval = 0

        init(mover: ListMover) {
            self.mover = mover
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("made in code only") }

        /// Where the rows lie, taken from this view: it is as large as they are with their padding,
        /// wherever SwiftUI puts a list that is shorter than the screen.
        fileprivate func room(in list: UIScrollView) -> ListRoom {
            let content = convert(bounds, to: list)
            return ListRoom(
                height: list.bounds.height,
                coveredTop: list.adjustedContentInset.top,
                coveredBottom: list.adjustedContentInset.bottom,
                rowsTop: content.minY + ListMover.roomAboveRows,
                contentEnd: content.maxY)
        }

        /// Whether something was presented over the app's pages, such as a sheet or a file.
        fileprivate var isObscured: Bool {
            window?.rootViewController?.presentedViewController != nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // It holds this view, so it has to end when the page goes.
            frames?.invalidate()
            frames = nil
            guard window != nil else { return }
            list = enclosingList
            mover.finder = self
            lastFrame = CACurrentMediaTime()
            let tick = #selector(frame(_:))
            let frames = CADisplayLink(target: self, selector: tick)
            frames.add(to: .main, forMode: .common)
            self.frames = frames
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            mover.placeDuringLayout()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            mover.placeDuringLayout()
        }

        private var enclosingList: UIScrollView? {
            var outer = superview
            while let view = outer, !(view is UIScrollView) { outer = view.superview }
            return outer as? UIScrollView
        }

        @objc private func frame(_ frames: CADisplayLink) {
            let passed = max(0, frames.timestamp - lastFrame)
            lastFrame = frames.timestamp
            mover.look(after: passed)
        }
    }
}

extension UIScrollView {
    fileprivate var motion: ListAnchor.Motion {
        if isTracking { return .byHand }
        // It still counts as dragged while a fling coasts.
        return isDragging || isDecelerating || isScrollAnimating ? .byItself : .still
    }
}
