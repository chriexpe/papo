//! Which history a window asks for, and when: the page past either end as the reader nears it, and
//! each gap as it comes near. The window sends the requests.

public import PapoFFI

/// Rows within this many of an end start loading the page past it.
private let pageAheadRows = 20

/// A gap within this many rows of the visible ones fills itself.
private let gapAheadRows = 10

/// What a window has loaded, is loading and failed to load, for the screen to show.
public struct HistoryProgress: Equatable, Sendable {
    /// Loading the page past one end of the window.
    public enum Edge: Equatable, Sendable {
        case idle
        case loading
        /// Asked for again when the reader moves on, when the connection is back, or by `retry`.
        case failed
        /// The channel has nothing more that way.
        case exhausted
    }

    public fileprivate(set) var older = Edge.idle

    /// Exhausted from the start in a live window, which follows new messages by itself.
    public fileprivate(set) var newer: Edge

    /// Gaps whose fill failed. They wait for the connection to be back, or for `retry`.
    public fileprivate(set) var failedGaps: Set<FfiHistoryGap> = []

    /// Gaps that a page came back for and that are there all the same, as the one at the newest end
    /// while there is no connection. Asking again brings the same, until there is one.
    fileprivate(set) var unmovedGaps: Set<FfiHistoryGap> = []

    /// What stands in place of the messages that are missing at a gap.
    public enum GapNotice: Equatable, Sendable {
        case loading
        case failed
        /// Nothing at all.
        case none
    }

    /// `isAtNewest` says that no message comes after the gap. What is missing there is only newer
    /// than what is saved here: it arrives by itself, and without a connection the page says so.
    func notice(at gap: FfiHistoryGap, isAtNewest: Bool, isOnline: Bool) -> GapNotice {
        if isAtNewest { return isOnline && failedGaps.contains(gap) ? .failed : .none }
        return failedGaps.contains(gap) || unmovedGaps.contains(gap) ? .failed : .loading
    }

    fileprivate subscript(direction: FfiTimelineDirection) -> Edge {
        get { direction == .older ? older : newer }
        set { if direction == .older { older = newValue } else { newer = newValue } }
    }
}

/// History a window should ask the SDK for.
enum HistoryRequest: Equatable, Sendable {
    case page(FfiTimelineDirection)
    case gap(FfiHistoryGap)
}

enum HistoryAnswer: Equatable, Sendable {
    case page(hasMore: Bool)
    /// The window has other rows since. They say what is still missing.
    case stale
    case failed
}

/// The requests of one window.
struct HistoryPaging: Sendable {
    private(set) var progress: HistoryProgress

    private var filling: FfiHistoryGap?

    /// The outermost visible message each way when history was last asked for.
    private var outermost: [FfiTimelineDirection: TimelineRowID] = [:]

    /// What `outermost` was when a page failed. The page is asked for again once it is another: a
    /// loading row that comes and goes is no reason.
    private var failedAt: [FfiTimelineDirection: TimelineRowID] = [:]

    init(isLive: Bool) {
        progress = HistoryProgress(newer: isLive ? .exhausted : .idle)
    }

    /// The requests that these visible rows call for. Each counts as sent, and is not returned
    /// again until it was answered.
    mutating func due<Rows: RandomAccessCollection>(
        rows: Rows, visible: Range<Int>
    ) -> [HistoryRequest] where Rows.Element == TimelineRowID, Rows.Index == Int {
        let visible = visible.clamped(to: rows.startIndex..<rows.endIndex)
        guard !visible.isEmpty else { return [] }
        outermost[.older] = rows[visible].first(where: \.isMessage)
        outermost[.newer] = rows[visible].last(where: \.isMessage)

        var requests: [HistoryRequest] = []
        let rowsLeft: KeyValuePairs<FfiTimelineDirection, Int> = [
            .older: visible.lowerBound - rows.startIndex,
            .newer: rows.endIndex - visible.upperBound,
        ]
        for (direction, count) in rowsLeft
        where count < pageAheadRows && canPage(direction) && !isBusy(direction, rows) {
            progress[direction] = .loading
            requests.append(.page(direction))
        }
        if filling == nil, let gap = gapToFill(rows, near: visible) {
            filling = gap
            requests.append(.gap(gap))
        }
        return requests
    }

    /// Records what came back for a request.
    mutating func answered(_ request: HistoryRequest, _ answer: HistoryAnswer) {
        switch request {
        case .page(let direction):
            switch answer {
            case .page(let hasMore): progress[direction] = hasMore ? .idle : .exhausted
            case .stale: progress[direction] = .idle
            case .failed:
                progress[direction] = .failed
                failedAt[direction] = outermost[direction]
            }
        case .gap(let gap):
            filling = nil
            switch answer {
            // A gap that got smaller is another one: it starts at another message.
            case .page: progress.unmovedGaps.insert(gap)
            case .stale: break
            case .failed: progress.failedGaps.insert(gap)
            }
        }
    }

    /// Lets a gap that failed, or stayed as it was, fill itself again once it is near.
    mutating func retry(_ gap: FfiHistoryGap) {
        progress.failedGaps.remove(gap)
        progress.unmovedGaps.remove(gap)
    }

    /// Lets a failed page load again while the reader is near that end.
    mutating func retry(_ direction: FfiTimelineDirection) {
        if progress[direction] == .failed {
            progress[direction] = .idle
        }
    }

    mutating func retryAll() {
        retry(.older)
        retry(.newer)
        progress.failedGaps = []
        progress.unmovedGaps = []
    }

    private func canPage(_ direction: FfiTimelineDirection) -> Bool {
        switch progress[direction] {
        case .idle: true
        case .loading, .exhausted: false
        case .failed: outermost[direction] != failedAt[direction]
        }
    }

    /// Whether the SDK is loading that way. It takes one request each way at a time, for a page or
    /// a gap. Its loading row stays in rows from before the answer, whose ends and gaps are old.
    private func isBusy<Rows: RandomAccessCollection>(
        _ direction: FfiTimelineDirection, _ rows: Rows
    ) -> Bool where Rows.Element == TimelineRowID, Rows.Index == Int {
        let end = direction == .older ? rows.first : rows.last
        return progress[direction] == .loading || filling?.direction == direction
            || end == .loading(direction)
    }

    private func gapToFill<Rows: RandomAccessCollection>(
        _ rows: Rows, near visible: Range<Int>
    ) -> FfiHistoryGap? where Rows.Element == TimelineRowID, Rows.Index == Int {
        let near = (visible.lowerBound - gapAheadRows)..<(visible.upperBound + gapAheadRows)
        return rows[near.clamped(to: rows.startIndex..<rows.endIndex)].lazy
            .compactMap { row in if case .gap(let gap) = row { gap } else { nil } }
            .first { gap in
                !progress.failedGaps.contains(gap) && !progress.unmovedGaps.contains(gap)
                    && !isBusy(gap.direction, rows)
            }
    }
}
