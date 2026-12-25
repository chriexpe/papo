import PapoFFI
import Testing

@testable import PapoModel

@Suite struct HistoryPagingTests {
    private func messages(_ numbers: Range<Int>) -> [TimelineRowID] {
        numbers.map { .message("\($0)") }
    }

    private func gap(_ id: String, _ direction: FfiTimelineDirection = .older) -> FfiHistoryGap {
        FfiHistoryGap(cursor: FfiHistoryCursor(createdAt: "", id: id), direction: direction)
    }

    @Test func aLiveWindowPagesOnlyOlderAndOnlyNearItsTop() {
        var paging = HistoryPaging(isLive: true)
        let rows = messages(0..<100)
        #expect(paging.due(rows: rows, visible: 50..<61) == [])
        #expect(paging.due(rows: rows, visible: 90..<100) == [])
        #expect(paging.due(rows: rows, visible: 19..<31) == [.page(.older)])
        #expect(paging.due(rows: rows, visible: 0..<11) == [], "one page at a time")
    }

    @Test func aFocusedWindowPagesBothWaysUntilEachEndIsReached() {
        var paging = HistoryPaging(isLive: false)
        let rows = messages(0..<10)
        #expect(paging.due(rows: rows, visible: 0..<10) == [.page(.older), .page(.newer)])
        paging.answered(.page(.older), .page(hasMore: false))
        paging.answered(.page(.newer), .page(hasMore: true))
        #expect(paging.due(rows: rows, visible: 0..<10) == [.page(.newer)])
        #expect(paging.progress.older == .exhausted)
    }

    @Test func rowsFromBeforeTheAnswerCallForNothingMore() {
        var paging = HistoryPaging(isLive: true)
        let before = [.loading(.older), .gap(gap("a"))] + messages(20..<50)
        #expect(paging.due(rows: messages(20..<50), visible: 0..<9) == [.page(.older)])
        paging.answered(.page(.older), .page(hasMore: true))
        #expect(paging.due(rows: before, visible: 0..<9) == [])
        #expect(paging.due(rows: messages(0..<50), visible: 0..<9) == [.page(.older)])
    }

    @Test func aFailedPageWaitsForAnotherMessageAtThatEnd() {
        var paging = HistoryPaging(isLive: true)
        let rows = messages(0..<30)
        #expect(paging.due(rows: rows, visible: 0..<6) == [.page(.older)])
        paging.answered(.page(.older), .failed)
        #expect(paging.progress.older == .failed)

        let withDay = [.day(before: "0")] + rows
        #expect(paging.due(rows: withDay, visible: 0..<6) == [])
        #expect(paging.due(rows: rows, visible: 0..<7) == [])
        #expect(paging.due(rows: rows, visible: 1..<7) == [.page(.older)])
    }

    @Test func whatFailedIsAskedForAgainOnceItMayWork() {
        var paging = HistoryPaging(isLive: true)
        let missing = gap("a", .newer)
        let rows = messages(0..<5) + [.gap(missing)] + messages(5..<9)
        let all: [HistoryRequest] = [.page(.older), .gap(missing)]
        #expect(paging.due(rows: rows, visible: 0..<10) == all)
        paging.answered(.page(.older), .failed)
        paging.answered(.gap(missing), .failed)
        #expect(paging.due(rows: rows, visible: 0..<10) == [])

        paging.retry(.older)
        #expect(paging.due(rows: rows, visible: 0..<10) == [.page(.older)])
        paging.answered(.page(.older), .failed)
        paging.retryAll()
        #expect(paging.due(rows: rows, visible: 0..<10) == all)
    }

    @Test func gapsNearTheReaderFillOneAtATimeAndAFailedOneWaitsForRetry() {
        var paging = HistoryPaging(isLive: true)
        let first = gap("a")
        let second = gap("b")
        var rows = messages(0..<120)
        rows.insert(.gap(gap("far")), at: 80)
        rows.insert(.gap(second), at: 45)
        rows.insert(.gap(first), at: 40)

        #expect(paging.due(rows: rows, visible: 36..<51) == [.gap(first)])
        #expect(paging.due(rows: rows, visible: 36..<51) == [])
        paging.answered(.gap(first), .failed)
        #expect(paging.progress.failedGaps == [first])
        #expect(paging.due(rows: rows, visible: 36..<51) == [.gap(second)])
        paging.answered(.gap(second), .page(hasMore: false))

        paging.retry(first)
        #expect(paging.due(rows: rows, visible: 36..<51) == [.gap(first)])
    }

    @Test func aGapWaitsForAPageTheSameWayAndIsNotFailedByOldRows() {
        var paging = HistoryPaging(isLive: true)
        let missing = gap("a")
        let rows = messages(0..<5) + [.gap(missing)] + messages(5..<30)
        #expect(paging.due(rows: rows, visible: 0..<6) == [.page(.older)])
        paging.answered(.page(.older), .page(hasMore: false))
        #expect(paging.due(rows: rows, visible: 0..<6) == [.gap(missing)])
        paging.answered(.gap(missing), .stale)
        #expect(paging.progress.failedGaps.isEmpty)
    }

    @Test func aGapThatAPageDidNotMoveWaitsForTheConnectionOrForRetry() {
        var paging = HistoryPaging(isLive: true)
        let newest = gap("29", .newer)
        let rows = messages(0..<30) + [.gap(newest)]
        for letAgain in [{ $0.retry(newest) }, { $0.retryAll() }] as [(inout HistoryPaging) -> Void]
        {
            #expect(paging.due(rows: rows, visible: 22..<31) == [.gap(newest)])
            paging.answered(.gap(newest), .page(hasMore: false))
            #expect(paging.due(rows: rows, visible: 22..<31) == [])
            #expect(paging.progress.failedGaps.isEmpty)
            letAgain(&paging)
        }
    }

    @Test func aGapLoadsUntilItFailsAndStaysQuietAtTheNewestEnd() {
        var paging = HistoryPaging(isLive: true)
        let missing = gap("a", .newer)
        func notice(atNewest: Bool, online: Bool = true) -> HistoryProgress.GapNotice {
            paging.progress.notice(at: missing, isAtNewest: atNewest, isOnline: online)
        }
        #expect(notice(atNewest: false) == .loading)
        #expect(notice(atNewest: true) == .none)

        // What it brings without a connection.
        paging.answered(.gap(missing), .page(hasMore: false))
        #expect(notice(atNewest: false, online: false) == .failed)
        #expect(notice(atNewest: true, online: false) == .none)

        paging.retryAll()
        #expect(notice(atNewest: false) == .loading)

        paging.answered(.gap(missing), .failed)
        #expect(notice(atNewest: false) == .failed)
        #expect(notice(atNewest: true) == .failed)
        #expect(notice(atNewest: true, online: false) == .none)
    }

    @Test func nothingIsAskedForBeforeRowsShow() {
        var paging = HistoryPaging(isLive: false)
        #expect(paging.due(rows: messages(0..<5), visible: 0..<0) == [])
        #expect(paging.due(rows: [], visible: 0..<5) == [])
    }
}
