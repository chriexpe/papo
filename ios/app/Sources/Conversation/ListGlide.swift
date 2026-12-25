//! Lets the list glide to a place instead of being there at once. The list goes there first, since only
//! then the rows around that place have their real heights, and comes back by as much of the way as
//! `JumpGlide` shows. Nobody sees that. Every row that goes by is measured by then, so none of them
//! moves the others. When to glide is `MessageListController`'s.

import PapoModel
import UIKit

final class ListGlide: NSObject {
    /// Where the list is or goes, by a row. That row can move when others are measured.
    struct Spot {
        let row: IndexPath
        /// How far the list's offset is below the row's upper edge.
        let depth: CGFloat
    }

    private struct Way {
        let glide: JumpGlide
        let place: ListPlace
        let target: Spot
        /// When the first frame showed.
        var beginning: CFTimeInterval?
    }

    /// The list is at the place, or a finger stopped it on the way.
    var ended: (_ byHand: Bool) -> Void = { _ in }

    private let list: MessageCollection
    private var way: Way?
    private var frames: CADisplayLink?

    init(of list: MessageCollection) {
        self.list = list
        super.init()
    }

    var isUnderWay: Bool { way != nil }

    /// Where the list is now. Nil while it has no row, and while a finger holds it.
    var start: Spot? {
        guard !list.isTracking else { return nil }
        return list.indexPathsForVisibleItems.min().flatMap(spot(by:))
    }

    /// The list is at `place` already, where `row` shows, and now glides there from `start`.
    func begin(from start: Spot, to place: ListPlace, showing row: IndexPath) {
        guard let target = spot(by: row), let glide = goBack(from: target, towards: start)
        else { return }
        way = Way(glide: glide, place: place, target: target)
        let frames = CADisplayLink(target: self, selector: #selector(step))
        frames.add(to: .main, forMode: .common)
        self.frames = frames
    }

    /// Leaves the list where it is on the way. Gives the place that it does not get to.
    @discardableResult
    func stop() -> ListPlace? {
        frames?.invalidate()
        frames = nil
        defer { way = nil }
        return way?.place
    }

    @objc private func step(_ frames: CADisplayLink) {
        guard var way, let target = offset(of: way.target) else { return end(byHand: false) }
        guard !list.isTracking else { return end(byHand: true) }
        // The first frame can come late, and would leave out the beginning.
        let beginning = way.beginning ?? frames.targetTimestamp
        way.beginning = beginning
        self.way = way
        // Out of sight, as under another page, it is there at once.
        let ahead =
            list.window == nil ? 0 : way.glide.ahead(after: frames.targetTimestamp - beginning)
        list.contentOffset.y = target - ahead
        if ahead == 0 { end(byHand: false) }
    }

    private func end(byHand: Bool) {
        stop()
        ended(byHand)
    }

    /// Puts the list where the glide begins. Rows are measured there for the first time, by which the
    /// way can turn out longer or shorter. Nil when the list stays at the target.
    private func goBack(from target: Spot, towards start: Spot) -> JumpGlide? {
        var glide: JumpGlide?
        UIView.performWithoutAnimation {
            for _ in 1...3 {
                guard let end = offset(of: target), let beginning = offset(of: start) else {
                    return
                }
                glide = JumpGlide(
                    way: end - beginning, rows: abs(target.row.item - start.row.item),
                    screen: list.bounds.inset(by: list.adjustedContentInset).height)
                let offset = end - (glide?.length ?? 0)
                guard abs(list.contentOffset.y - offset) >= 1 else { return }
                list.contentOffset.y = offset
                list.layoutIfNeeded()
            }
        }
        return glide
    }

    private func spot(by row: IndexPath) -> Spot? {
        top(of: row).map { Spot(row: row, depth: list.contentOffset.y - $0) }
    }

    /// The offset with which the list is there.
    private func offset(of spot: Spot) -> CGFloat? {
        top(of: spot.row).map { $0 + spot.depth }
    }

    private func top(of row: IndexPath) -> CGFloat? {
        list.collectionViewLayout.layoutAttributesForItem(at: row)?.frame.minY
    }
}
