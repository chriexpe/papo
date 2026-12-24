//! What a list of messages keeps in place while rows, bars and the keyboard change around it: the
//! newest message, the message it was sent to, or the rows being read. This only does the sums. The
//! list on screen measures itself, asks once a frame, and is the one place that moves.

import Foundation

/// A list, what covers it, and where its content lies, in points. Content counts as in
/// `UIScrollView`: at offset 0 its top is at the list's own top, under the bar.
public struct ListRoom: Equatable, Sendable {
    public var height: Double
    /// What the bars and the keyboard cover of its height.
    public var coveredTop: Double
    public var coveredBottom: Double
    /// Where the first row starts, below the empty content above it.
    public var rowsTop: Double
    /// Where the content ends, with the empty part below the last row.
    public var contentEnd: Double

    public init(
        height: Double, coveredTop: Double, coveredBottom: Double, rowsTop: Double,
        contentEnd: Double
    ) {
        self.height = height
        self.coveredTop = coveredTop
        self.coveredBottom = coveredBottom
        self.rowsTop = rowsTop
        self.contentEnd = contentEnd
    }

    var start: Double { -coveredTop }
    /// Where the end of the content rests on what covers the bottom.
    var end: Double { max(start, contentEnd + coveredBottom - height) }

    /// What shows between the bars, counted from the top of the first row.
    public func visible(at offset: Double) -> Range<Double> {
        let top = offset + coveredTop - rowsTop
        return top..<max(top, offset + height - coveredBottom - rowsTop)
    }
}

/// The rows of a drawn image and how high each of them is.
public struct MeasuredRows: Equatable, Sendable {
    public let ids: [TimelineRowID]
    /// One for each row; nil until it was measured.
    public let heights: [Double?]

    public init(ids: [TimelineRowID], heights: [Double?]) {
        self.ids = ids
        self.heights = heights
    }

    public var isComplete: Bool { !heights.contains(nil) }

    /// Nil when a row above it, or the row itself, is not measured yet.
    fileprivate func top(of index: Int) -> Double? {
        var top = 0.0
        for height in heights[..<index] {
            guard let height else { return nil }
            top += height
        }
        return heights[index] == nil ? nil : top
    }
}

public struct ListAnchor: Sendable {
    public enum Motion: Sendable {
        case still
        /// A finger moves the list, or lies on it.
        case byHand
        /// Its momentum moves it, or iOS does, as for VoiceOver and a tap on the clock.
        case byItself
    }

    private enum Place: Equatable {
        case newest
        /// At the top, below what lies over it.
        case message(String)
        /// This row's top so far above what covers the bottom.
        case row(TimelineRowID, aboveBottom: Double)
    }

    private struct Moment {
        let room: ListRoom
        let rows: MeasuredRows
        let offset: Double
    }

    /// The list was sent somewhere and is not there yet. The rows that show only fly past.
    public private(set) var isTravelling = false
    /// Whether the list was put where it opens.
    public private(set) var hasOpened = false
    /// How much lies over the upper end of the rows, below what the bar covers. A message that the
    /// list goes to stops below it; rows that are in place stay there when it changes.
    public var covered = 0.0
    /// Whether everything around the list still falls into place, as while its page comes in.
    public var isOpening: Bool { openingLeft != nil }

    private var place: Place
    /// What is around the rows changed, and they are not back in place yet.
    private var isSettling = false
    /// The seconds in which the list has to be right at once, not on its way. They also end when the
    /// reader takes over.
    private var openingLeft: Double? = 1
    private var last: Moment?

    private let followsNewest: Bool

    /// `followsNewest` is false for a window that new messages do not reach: its end is not the
    /// newest message, and more rows may come in there.
    public init(opening: ListPlace, followsNewest: Bool) {
        self.followsNewest = followsNewest
        place =
            switch opening {
            case .newest: .newest
            case .message(let id): .message(id)
            }
    }

    /// Sends the list somewhere. It goes there with the next frames.
    public mutating func go(to destination: ListPlace) {
        place =
            switch destination {
            case .newest: .newest
            case .message(let id): .message(id)
            }
        isTravelling = true
    }

    /// Whether the end of the last row shows, or would if the list were not still catching up.
    public func isAtEnd(at offset: Double, in room: ListRoom) -> Bool {
        place == .newest || room.end - offset <= Self.nearby
    }

    /// Where the list belongs in this frame, `seconds` after the one before; nil where it is.
    ///
    /// Never says anything else while a finger or momentum moves the list, unless it was sent
    /// somewhere: that ends the momentum. `atOnce` leaves out the way there, for Reduce Motion.
    public mutating func offset(
        after seconds: Double, from offset: Double, _ motion: Motion, in room: ListRoom,
        _ rows: MeasuredRows, atOnce: Bool
    ) -> Double? {
        let before = last
        let next = step(
            from: offset, share: 1 - exp(-12 * max(0, seconds)), motion, room, rows,
            before, atOnce: atOnce)
        openingLeft = openingLeft.flatMap { $0 > seconds ? $0 - seconds : nil }
        if case .message = place, hasOpened, !isOpening, !isTravelling {
            keep(next ?? offset, room, rows)
        }
        last = Moment(room: room, rows: rows, offset: next ?? offset)
        return next
    }

    /// `share` is how much of the way is covered now: most of it in a quarter second, whatever
    /// frames were dropped.
    private mutating func step(
        from offset: Double, share: Double, _ motion: Motion, _ room: ListRoom,
        _ rows: MeasuredRows, _ before: Moment?, atOnce: Bool
    ) -> Double? {
        if motion == .byHand || (motion == .byItself && !isTravelling) {
            isTravelling = false
            isSettling = false
            openingLeft = nil
            keep(offset, room, rows)
            return nil
        }
        let hasOtherRows = before?.rows != rows || before?.room.contentEnd != room.contentEnd
        if hasOtherRows || before?.room != room { isSettling = true }
        guard isSettling || isTravelling else {
            // Nothing changed around it, so whoever moved it meant to.
            if let before, abs(before.offset - offset) > 1 { keep(offset, room, rows) }
            return nil
        }
        guard let target = target(room, rows) else { return nil }

        let staysWithRows = place != .newest && !isTravelling && hasOtherRows
        let way = target - offset
        // The last points go at once: a share of them would round to nothing.
        guard atOnce || openingLeft != nil || staysWithRows || abs(way) < 4 else {
            return offset + way * share
        }
        hasOpened = true
        isSettling = false
        if isTravelling {
            isTravelling = false
            keep(target, room, rows)
        }
        return way == 0 ? nil : target
    }

    /// Stays from now on with what shows at this offset.
    private mutating func keep(_ offset: Double, _ room: ListRoom, _ rows: MeasuredRows) {
        if followsNewest, room.end - offset <= Self.nearby {
            place = .newest
            return
        }
        // The lowest message: with it the rows go along when the keyboard opens, and stay when
        // older ones come in above them.
        let visible = room.visible(at: offset)
        var top = 0.0
        var lowest: Place?
        for (id, height) in zip(rows.ids, rows.heights) {
            guard let height, top < visible.upperBound else { break }
            if id.isKept, top + height > visible.lowerBound {
                lowest = .row(id, aboveBottom: visible.upperBound - top)
            }
            top += height
        }
        if let lowest { place = lowest }
    }

    /// Nil while a row that it takes to tell is not measured. A row that is gone leaves the list
    /// where it is, and one that opens there at its end.
    private mutating func target(_ room: ListRoom, _ rows: MeasuredRows) -> Double? {
        let id: TimelineRowID
        switch place {
        case .newest: return room.end
        case .message(let messageId): id = .message(messageId)
        case .row(let row, _): id = row
        }
        guard let index = rows.ids.firstIndex(of: id) else {
            let nearest = min(max(room.start, last?.offset ?? room.end), room.end)
            keep(nearest, room, rows)
            return nearest
        }
        guard let top = rows.top(of: index) else { return nil }
        let offset =
            switch place {
            case .row(_, let aboveBottom):
                room.rowsTop + top + aboveBottom - room.height + room.coveredBottom
            case .newest, .message: room.rowsTop + top - room.coveredTop - covered
            }
        return min(max(room.start, offset), room.end)
    }

    /// About a line of text, in points: that close to the end is at the newest message.
    private static let nearby = 40.0
}

extension TimelineRowID {
    /// Whether the row stays what it is while history around it loads.
    fileprivate var isKept: Bool {
        switch self {
        case .message, .unsent: true
        case .day, .unread, .gap, .loading, .unknown: false
        }
    }
}
