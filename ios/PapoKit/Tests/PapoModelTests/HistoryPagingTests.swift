import PapoFFI
import Testing

@testable import PapoModel

@Suite struct HistoryPagingTests {
    private func messages(_ numbers: Range<Int>) -> [TimelineRowID] {
        numbers.map { .message("\($0)") }
    }

    private func gap(_ id: String) -> FfiHistoryGap {
        FfiHistoryGap(cursor: FfiHistoryCursor(createdAt: "", id: id), direction: .older)
    }

    private func page(hasMore: Bool) -> FfiTimelinePage {
        FfiTimelinePage(generation: 1, messageCount: 1, hasMore: hasMore)
    }

    @Test func aLiveWindowPagesOnlyOlderAndOnlyNearItsTop() {
        var history = HistoryPaging(isLive: true)
        let rows = messages(0..<100)
        #expect(history.due(rows: rows, visible: Set(rows[50...60])) == [])
        #expect(history.due(rows: rows, visible: Set(rows[90...99])) == [])
        #expect(history.due(rows: rows, visible: Set(rows[19...30])) == [.page(.older)])
        #expect(history.due(rows: rows, visible: Set(rows[0...10])) == [], "one page at a time")
    }

    @Test func aFocusedWindowPagesBothWaysUntilEachEndIsReached() {
        var history = HistoryPaging(isLive: false)
        let rows = messages(0..<10)
        #expect(history.due(rows: rows, visible: Set(rows)) == [.page(.older), .page(.newer)])
        history.answered(.page(.older), page: page(hasMore: false))
        history.answered(.page(.newer), page: page(hasMore: true))
        #expect(history.due(rows: rows, visible: Set(rows)) == [.page(.newer)])
        #expect(history.older == .exhausted)
    }

    @Test func aFailedPageWaitsForAnotherMessageAtThatEnd() {
        var history = HistoryPaging(isLive: true)
        let rows = messages(0..<30)
        #expect(history.due(rows: rows, visible: Set(rows[0...5])) == [.page(.older)])
        history.answered(.page(.older), page: nil)

        let withLoadingRow = [.loading(.older)] + rows
        #expect(history.due(rows: withLoadingRow, visible: Set(withLoadingRow[0...5])) == [])
        #expect(history.due(rows: rows, visible: Set(rows[0...6])) == [])
        #expect(history.due(rows: rows, visible: Set(rows[1...6])) == [.page(.older)])
    }

    @Test func gapsNearTheReaderFillOneAtATimeAndAFailedOneWaitsForRetry() {
        var history = HistoryPaging(isLive: true)
        let first = gap("a")
        let second = gap("b")
        let far = gap("c")
        var rows = messages(0..<120)
        rows.insert(.gap(far), at: 80)
        rows.insert(.gap(second), at: 45)
        rows.insert(.gap(first), at: 40)
        let visible = Set(rows[36...50])

        #expect(history.due(rows: rows, visible: visible) == [.gap(first)])
        #expect(history.due(rows: rows, visible: visible) == [])
        history.answered(.gap(first), page: nil)
        #expect(history.failedGaps == [first])
        #expect(history.due(rows: rows, visible: visible) == [.gap(second)])
        history.answered(.gap(second), page: page(hasMore: false))

        history.retry(first)
        #expect(history.due(rows: rows, visible: visible) == [.gap(first)])
    }

    @Test func nothingIsAskedForBeforeRowsShow() {
        var history = HistoryPaging(isLive: false)
        #expect(history.due(rows: messages(0..<5), visible: []) == [])
        #expect(history.due(rows: [], visible: Set(messages(0..<5))) == [])
    }
}
