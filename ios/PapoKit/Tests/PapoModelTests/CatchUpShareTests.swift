import PapoFFI
import Testing

@testable import PapoModel

@Suite struct CatchUpShareTests {
    private let rows: [TimelineRowID] = (0..<40).map { .message("\($0)") }

    /// Marks of a block from `first` to the newest message, seen from the bottom.
    private func marks(from first: Int, needsHistory: Bool = false) throws -> CatchUpMarks {
        let block = FfiTimelineCatchUp(
            startAfterId: nil, startTargetId: "\(first)", endBeforeId: "39",
            needsHistory: needsHistory, seeking: false)
        return try #require(
            CatchUpMarks(of: block, in: rows, visible: 30..<40, reachedOldest: false))
    }

    @Test func theShareIsOfTheMostThatWereSkippedAtOnce() throws {
        var share = CatchUpShare()
        #expect(share.left == nil)
        share.update(isBehind: true, try marks(from: 29))
        #expect(share.left == 1)
        share.update(isBehind: true, try marks(from: 34))
        #expect(share.left == 0.5)
        share.update(isBehind: true, try marks(from: 19))
        #expect(share.left == 1, "more were skipped meanwhile")
    }

    @Test func nobodyKnowsTheShareWhileHistoryIsMissing() throws {
        var share = CatchUpShare()
        share.update(isBehind: true, try marks(from: 29))
        share.update(isBehind: true, nil)
        #expect(share.left == 1, "a window that has drawn nothing yet says nothing")
        share.update(isBehind: true, try marks(from: 34, needsHistory: true))
        #expect(share.left == nil)
    }

    @Test func theNextTimeSomethingIsSkippedCountsFromTheStart() throws {
        var share = CatchUpShare()
        share.update(isBehind: true, try marks(from: 19))
        share.update(isBehind: false, nil)
        #expect(share.left == nil)
        share.update(isBehind: true, try marks(from: 34))
        #expect(share.left == 1)
    }
}
