//! What a conversation shows of the messages its reader skipped: the glow at the edges, how much is
//! left, and where the button at the bottom leads. The SDK decides what was skipped and what was
//! read since; `ConversationWindow` finds and clears it.

public import PapoFFI

/// An edge starts to glow this many rows before a skipped message, or one screen if that is more.
private let leastGlowReachRows = 10

/// Where the skipped messages are from the visible rows, and how many are left.
public struct CatchUpMarks: Equatable, Sendable {
    /// How strongly the top edge glows for skipped messages above it, from 0 to 1.
    public let above: Double

    /// As `above`, for the bottom edge.
    public let below: Double

    /// Nil while history of the block is missing: how many it holds is not known then.
    public let remaining: Int?
}

extension CatchUpMarks {
    /// Nil when nothing is on screen.
    init?<Rows: RandomAccessCollection>(
        of block: FfiTimelineCatchUp, in rows: Rows, visible: Range<Int>, reachedOldest: Bool
    ) where Rows.Element == TimelineRowID, Rows.Index == Int {
        let visible = visible.clamped(to: rows.startIndex..<rows.endIndex)
        guard !visible.isEmpty else { return nil }
        let start = block.firstRow(in: rows)
        let end = rows.firstIndex(of: .message(block.endBeforeId))
        let reach = max(leastGlowReachRows, visible.count)

        // Rows between the edge of the screen and the nearest skipped message past it.
        var rowsAbove: Int?
        var rowsBelow: Int?
        let blockAbove = (start ?? rows.startIndex)..<(end ?? rows.endIndex)
        if block.needsHistory, let end, visible.lowerBound <= end {
            // The missing part of the block is right above, however far its loaded rows are.
            rowsAbove = 0
        } else if start != nil || end != nil,
            let nearest = rows.lastContent(in: blockAbove, before: visible.lowerBound)
        {
            rowsAbove = visible.lowerBound - 1 - nearest
        } else if block.needsHistory || (start == nil && end != nil && !reachedOldest) {
            // It begins before the oldest row that is loaded.
            rowsAbove = visible.lowerBound - rows.startIndex
        }
        if start != nil || end != nil {
            if let nearest = rows.firstContent(in: blockAbove, from: visible.upperBound) {
                rowsBelow = nearest - visible.upperBound
            } else if let start, end == nil, visible.upperBound > start {
                // It goes on after the newest row that is loaded.
                rowsBelow = rows.endIndex - visible.upperBound
            }
        }
        above = Self.glow(rowsAway: rowsAbove, reach: reach)
        below = Self.glow(rowsAway: rowsBelow, reach: reach)

        if !block.needsHistory, let start, let end, start <= end,
            !rows[start..<end].contains(where: \.isGap)
        {
            remaining = rows[start..<end].count(where: \.isMessage)
        } else {
            remaining = nil
        }
    }

    /// Full next to the edge, nothing past `reach`, and gentle at both ends.
    private static func glow(rowsAway: Int?, reach: Int) -> Double {
        guard let rowsAway, rowsAway <= reach else { return 0 }
        let nearness = 1 - Double(max(0, rowsAway)) / Double(reach + 1)
        return nearness * nearness * (3 - 2 * nearness)
    }
}

/// Where the button at the bottom of a conversation leads.
public enum WayDown: Equatable, Sendable {
    /// The first message that arrived while the reader was further up.
    case firstNew(FfiHistoryCursor)
    case newest
    /// Nowhere: the reader is at the newest message, and it clears what they skipped.
    case clearsCatchUp
}

extension WayDown {
    /// Nil when there is nothing to do: at the newest message with nothing skipped.
    ///
    /// `sawFirstNew` says that the reader was taken to the first new message already; the next
    /// step is the newest then, although messages between the two are still unseen.
    init?(_ reading: FfiTimelineReadingState?, atNewest: Bool, sawFirstNew: Bool) {
        let arrivals = reading?.arrivals
        if atNewest, reading?.catchUp == nil {
            return nil
        }
        if atNewest, arrivals?.count ?? 0 == 0 {
            self = .clearsCatchUp
        } else if !sawFirstNew, let first = arrivals?.oldestUnseen {
            self = .firstNew(first)
        } else {
            self = .newest
        }
    }
}

extension FfiTimelineCatchUp {
    /// The first row of the block, when the window holds it or the message just before it.
    fileprivate func firstRow<Rows: RandomAccessCollection>(in rows: Rows) -> Int?
    where Rows.Element == TimelineRowID, Rows.Index == Int {
        if let startTargetId, let first = rows.firstIndex(of: .message(startTargetId)) {
            return first
        }
        return
            startAfterId
            .flatMap { rows.firstIndex(of: .message($0)) }
            .map { $0 + 1 }
    }
}

extension RandomAccessCollection where Element == TimelineRowID, Index == Int {
    /// The last message or gap of `block` before `limit`. Day headings and the like say nothing.
    fileprivate func lastContent(in block: Range<Int>, before limit: Int) -> Int? {
        guard block.lowerBound < Swift.min(block.upperBound, limit) else { return nil }
        return self[block.lowerBound..<Swift.min(block.upperBound, limit)]
            .lastIndex { $0.isMessage || $0.isGap }
    }

    /// The first message or gap of `block` from `limit` on.
    fileprivate func firstContent(in block: Range<Int>, from limit: Int) -> Int? {
        guard Swift.max(block.lowerBound, limit) < block.upperBound else { return nil }
        return self[Swift.max(block.lowerBound, limit)..<block.upperBound]
            .firstIndex { $0.isMessage || $0.isGap }
    }
}

extension TimelineRowID {
    fileprivate var isGap: Bool {
        if case .gap = self { true } else { false }
    }
}
