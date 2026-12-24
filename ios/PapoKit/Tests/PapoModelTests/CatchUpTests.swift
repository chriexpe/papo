import PapoFFI
import Testing

@testable import PapoModel

@Suite struct CatchUpMarksTests {
    private func messages(_ numbers: Range<Int>) -> [TimelineRowID] {
        numbers.map { .message("\($0)") }
    }

    private func block(
        after: Int? = nil, from: Int?, before: Int, needsHistory: Bool = false
    ) -> FfiTimelineCatchUp {
        FfiTimelineCatchUp(
            startAfterId: after.map { "\($0)" }, startTargetId: from.map { "\($0)" },
            endBeforeId: "\(before)", needsHistory: needsHistory, seeking: false)
    }

    private func marks(
        _ block: FfiTimelineCatchUp, _ visible: Range<Int>, in rows: [TimelineRowID]? = nil,
        reachedOldest: Bool = false
    ) throws -> CatchUpMarks {
        try #require(
            CatchUpMarks(
                of: block, in: rows ?? messages(0..<60), visible: visible,
                reachedOldest: reachedOldest))
    }

    @Test func aFarBlockStaysQuietAndGlowsStrongerAsItComesNearer() throws {
        let skipped = block(after: 9, from: 10, before: 20)
        let far = try marks(skipped, 45..<53)
        #expect(far.above == 0 && far.below == 0)
        #expect(far.remaining == 10)
        let nearing = try marks(skipped, 28..<36)
        #expect(nearing.above > 0 && nearing.above < 0.5)
        let nearer = try marks(skipped, 23..<31)
        #expect(nearer.above > nearing.above && nearer.above < 1)
        let next = try marks(skipped, 20..<28)
        #expect(next.above == 1 && next.below == 0)
    }

    @Test func insideTheBlockBothEdgesGlow() throws {
        let skipped = block(after: 9, from: 10, before: 30)
        let inside = try marks(skipped, 16..<22)
        #expect(inside.above == 1 && inside.below == 1)
        let atItsStart = try marks(skipped, 10..<16)
        #expect(atItsStart.above == 0 && atItsStart.below == 1)
        let above = try marks(skipped, 0..<5)
        #expect(above.above == 0 && above.below > 0 && above.below < 1)
    }

    @Test func aTallScreenSeesFurtherThanTenRows() throws {
        let skipped = block(after: 9, from: 10, before: 20)
        #expect(try marks(skipped, 35..<40).above == 0)
        #expect(try marks(skipped, 35..<55).above > 0)
    }

    @Test func missingHistoryIsNeverCounted() throws {
        let skipped = block(from: nil, before: 5, needsHistory: true)
        let near = try marks(skipped, 0..<8)
        #expect(near.above == 1)
        #expect(near.remaining == nil)
        let far = try marks(skipped, 40..<48)
        #expect(far.above == 0)
        #expect(far.remaining == nil)

        let gap = FfiHistoryGap(
            cursor: FfiHistoryCursor(createdAt: "", id: "14"), direction: .older)
        let gapped = messages(0..<14) + [.gap(gap)] + messages(20..<40)
        let around = try marks(block(after: 9, from: 10, before: 30), 10..<14, in: gapped)
        #expect(around.below == 1)
        #expect(around.remaining == nil)
    }

    @Test func aBlockThatRunsPastTheLoadedRowsGlowsAtThatEnd() throws {
        let olderStart = block(after: 90, from: 91, before: 5)
        #expect(try marks(olderStart, 5..<12).above == 1)
        let newerEnd = block(after: 49, from: 50, before: 99)
        #expect(try marks(newerEnd, 52..<60).below == 1)

        // Every loaded row before the end was deleted; only what is not loaded can be left.
        let rows = messages(5..<30)
        #expect(try marks(olderStart, 0..<8, in: rows).above == 1)
        #expect(try marks(olderStart, 0..<8, in: rows, reachedOldest: true).above == 0)
    }

    @Test func aDayHeadingAloneDoesNotGlow() throws {
        let rows = messages(10..<19) + [.day(before: "30")] + messages(30..<40)
        let read = try marks(block(after: 9, from: 10, before: 30), 0..<9, in: rows)
        #expect(read.above == 0 && read.below == 0)
        #expect(read.remaining == 9)
    }

    @Test func nothingOnScreenHasNoMarks() {
        let skipped = block(after: 9, from: 10, before: 20)
        #expect(
            CatchUpMarks(of: skipped, in: messages(0..<0), visible: 0..<5, reachedOldest: true)
                == nil)
    }
}

@Suite struct WayDownTests {
    private let first = FfiHistoryCursor(createdAt: "", id: "new")

    private func reading(arrivals: UInt64, skipped: Bool) -> FfiTimelineReadingState {
        FfiTimelineReadingState(
            version: 1, generation: 1,
            catchUp: skipped
                ? FfiTimelineCatchUp(
                    startAfterId: nil, startTargetId: "1", endBeforeId: "9", needsHistory: false,
                    seeking: false) : nil,
            arrivals: FfiTimelineArrivals(
                count: arrivals, oldestUnseen: arrivals > 0 ? first : nil, liveHead: nil))
    }

    @Test func atTheNewestMessageItOnlyClearsWhatWasSkipped() {
        let quiet = reading(arrivals: 0, skipped: false)
        #expect(WayDown(quiet, atNewest: true, sawFirstNew: false) == nil)
        let skipped = reading(arrivals: 0, skipped: true)
        #expect(WayDown(skipped, atNewest: true, sawFirstNew: false) == .clearsCatchUp)
        #expect(WayDown(nil, atNewest: true, sawFirstNew: false) == nil)
    }

    @Test func fromFurtherUpItStopsAtTheFirstNewMessageOnce() {
        let new = reading(arrivals: 3, skipped: true)
        #expect(WayDown(new, atNewest: false, sawFirstNew: false) == .firstNew(first))
        #expect(WayDown(new, atNewest: false, sawFirstNew: true) == .newest)
        let none = reading(arrivals: 0, skipped: true)
        #expect(WayDown(none, atNewest: false, sawFirstNew: false) == .newest)
    }

    @Test func aMessageThatJustArrivedIsNotClearedAway() {
        let arrived = reading(arrivals: 1, skipped: true)
        #expect(WayDown(arrived, atNewest: true, sawFirstNew: false) == .firstNew(first))
    }
}
