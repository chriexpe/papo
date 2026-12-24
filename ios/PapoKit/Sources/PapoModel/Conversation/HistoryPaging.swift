//! Which history a window asks for, and when: the page past either end as the reader nears it, and
//! each gap as it comes near, one at a time. The window sends the requests.

public import PapoFFI

/// Rows within this many of an end start loading the page past it.
private let pageAheadRows = 20

/// A gap within this many rows of the visible ones fills itself.
private let gapAheadRows = 10

/// History a window should ask the SDK for.
enum HistoryRequest: Equatable, Sendable {
    case page(FfiTimelineDirection)
    case gap(FfiHistoryGap)
}

/// What one window has loaded, is loading and failed to load.
public struct HistoryPaging: Sendable {
    /// Loading the page past one end of the window.
    public enum Edge: Equatable, Sendable {
        case idle
        case loading
        /// The last page failed while this message was the visible one nearest that end. It is
        /// asked for again once another one is: a loading row that comes and goes is no reason.
        case failed(at: TimelineRowID?)
        /// The channel has nothing more that way.
        case exhausted
    }

    public private(set) var older = Edge.idle

    /// Exhausted from the start in a live window, which follows new messages by itself.
    public private(set) var newer: Edge

    /// Gaps whose fill failed. They wait for the reader to ask again; see `retry`.
    public private(set) var failedGaps: Set<FfiHistoryGap> = []

    private var filling: FfiHistoryGap?

    /// The outermost visible messages when history was last asked for.
    private var oldestVisible: TimelineRowID?
    private var newestVisible: TimelineRowID?

    init(isLive: Bool) {
        newer = isLive ? .exhausted : .idle
    }

    /// The requests that these visible rows call for. Each counts as sent, and is not returned
    /// again until it was answered.
    mutating func due(
        rows: some RandomAccessCollection<TimelineRowID>, visible: Set<TimelineRowID>
    ) -> [HistoryRequest] {
        guard let first = rows.firstIndex(where: visible.contains),
            let last = rows.lastIndex(where: visible.contains)
        else { return [] }
        oldestVisible = rows[first...last].first(where: \.isMessage)
        newestVisible = rows[first...last].last(where: \.isMessage)
        let rowsBefore = rows.distance(from: rows.startIndex, to: first)
        let rowsAfter = rows.distance(from: last, to: rows.endIndex) - 1

        var requests: [HistoryRequest] = []
        if rowsBefore < pageAheadRows, older.canAsk(at: oldestVisible) {
            older = .loading
            requests.append(.page(.older))
        }
        if rowsAfter < pageAheadRows, newer.canAsk(at: newestVisible) {
            newer = .loading
            requests.append(.page(.newer))
        }
        if filling == nil {
            let near = rows.dropFirst(max(0, rowsBefore - gapAheadRows))
                .dropLast(max(0, rowsAfter - gapAheadRows))
            let gaps = near.lazy.compactMap { row in
                if case .gap(let gap) = row { gap } else { nil }
            }
            if let gap = gaps.first(where: { !failedGaps.contains($0) }) {
                filling = gap
                requests.append(.gap(gap))
            }
        }
        return requests
    }

    /// Records what came back for a request; `page` is nil when it failed.
    mutating func answered(_ request: HistoryRequest, page: FfiTimelinePage?) {
        switch request {
        case .page(.older):
            older = Edge(after: page, at: oldestVisible)
        case .page(.newer):
            newer = Edge(after: page, at: newestVisible)
        case .gap(let gap):
            filling = nil
            if page == nil {
                failedGaps.insert(gap)
            }
        }
    }

    /// Lets a failed gap fill itself again once it is near.
    mutating func retry(_ gap: FfiHistoryGap) {
        failedGaps.remove(gap)
    }
}

extension HistoryPaging.Edge {
    fileprivate func canAsk(at visible: TimelineRowID?) -> Bool {
        switch self {
        case .idle: true
        case .loading, .exhausted: false
        case .failed(let failedAt): visible != failedAt
        }
    }

    fileprivate init(after page: FfiTimelinePage?, at visible: TimelineRowID?) {
        self =
            switch page {
            case .some(let page): page.hasMore ? .idle : .exhausted
            case .none: .failed(at: visible)
            }
    }
}
