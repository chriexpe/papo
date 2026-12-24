import PapoFFI
import Testing

@testable import PapoModel

/// Holds the reports by reference, because the test macros cannot call a mutating method.
private final class Reader {
    private var reports = ReadingReports()

    func due(seen messageIds: [String], revision: Int) -> ReadingReports.Report? {
        reports.due(seen: messageIds, revision: revision)
    }

    func answered(_ report: ReadingReports.Report, _ answer: ReadingReports.Answer) {
        reports.answered(report, answer)
    }

    func jumped() {
        reports.jumped()
    }
}

/// The cases of desktop's `timeline/reports.rs`, whose rules these are.
@Suite struct ReadingReportsTests {
    private let reader = Reader()

    @Test func theFirstReportIsAJumpAndTheNextContinues() throws {
        let first = try #require(reader.due(seen: ["1", "2"], revision: 4))
        #expect(first.isJump)
        #expect(first.revision == 4)
        reader.answered(first, .accepted)
        let next = try #require(reader.due(seen: ["2", "3"], revision: 5))
        #expect(!next.isJump)
    }

    @Test func oneReportAtATimeAndNoneForTheSameMessages() throws {
        let first = try #require(reader.due(seen: ["1"], revision: 1))
        #expect(reader.due(seen: ["2"], revision: 1) == nil, "one is on its way")
        reader.answered(first, .accepted)
        #expect(reader.due(seen: ["1"], revision: 2) == nil, "already reported")
        #expect(reader.due(seen: [], revision: 2) == nil, "nothing was seen")
        #expect(reader.due(seen: ["2"], revision: 2) != nil)
    }

    @Test func aStaleReportGoesAgainFromTheNextImageAsItWas() throws {
        let first = try #require(reader.due(seen: ["1"], revision: 1))
        reader.answered(first, .stale)
        #expect(reader.due(seen: ["1"], revision: 1) == nil, "the same image")
        let again = try #require(reader.due(seen: ["1"], revision: 2))
        #expect(again.isJump)
    }

    @Test func everyFormOfAStaleImageCounts() {
        #expect(FfiTimelineError.StaleSnapshot.isStaleImage)
        #expect(FfiTimelineError.History(reason: .staleSnapshot).isStaleImage)
        #expect(
            FfiTimelineError.Reading(reason: .History(reason: .staleSnapshot)).isStaleImage)
        #expect(
            FfiTimelineError.Reading(reason: .History(reason: .session(error: .Superseded)))
                .isStaleImage)
        #expect(FfiTimelineError.Reading(reason: .Failure(reason: .Superseded)).isStaleImage)
        #expect(!FfiTimelineError.Reading(reason: .History(reason: .cache)).isStaleImage)
        #expect(!FfiTimelineError.Released.isStaleImage)
    }

    @Test func aFailedReportWaitsForOtherMessages() throws {
        let first = try #require(reader.due(seen: ["1"], revision: 1))
        reader.answered(first, .failed)
        #expect(reader.due(seen: ["1"], revision: 2) == nil, "no hot retry")
        let next = try #require(reader.due(seen: ["1", "2"], revision: 2))
        #expect(next.isJump)
    }

    @Test func aJumpWhileAReportIsOnItsWayIsNotForgotten() throws {
        let first = try #require(reader.due(seen: ["1"], revision: 1))
        reader.jumped()
        reader.answered(first, .accepted)
        let next = try #require(reader.due(seen: ["90"], revision: 1))
        #expect(next.isJump)
    }
}
