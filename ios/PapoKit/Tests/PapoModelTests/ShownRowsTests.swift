import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ShownRowsTests {
    /// Four messages under their day, with an unsent one last: 20, then 100 points each.
    private let rows = places([
        (.day(before: "a"), 20), (.message("a"), 100), (.message("b"), 100), (.message("c"), 100),
        (.message("d"), 100), (.unsent("e"), 100),
    ])

    /// One below the other, from 0 on.
    private static func places(_ rows: [(TimelineRowID, Double)]) -> [RowPlace] {
        var end = 0.0
        return rows.enumerated().map { index, row in
            defer { end += row.1 }
            return RowPlace(index: index, id: row.0, top: end, bottom: end + row.1)
        }
    }

    /// Of `rows`, or of others.
    private func shown(
        _ others: [RowPlace]? = nil, from top: Double, to bottom: Double,
        coveredAbove above: Double = 0, coveredBelow below: Double = 0
    ) -> ShownRows {
        ShownRows(
            of: others ?? rows, visible: top..<bottom, coveredAbove: above, coveredBelow: below)
    }

    @Test func aMessageIsSeenOnceMostOfItShows() {
        let some = shown(from: 80, to: 270)
        #expect(some.rows == 1..<4)
        #expect(some.seen == ["b"], "40 of the first message show, and 50 of the third")
        #expect(shown(from: 60, to: 280).seen == ["a", "b", "c"])
    }

    @Test func onlyTheServersMessagesAreSeen() {
        let all = shown(from: -54, to: 600)
        #expect(all.rows == 0..<6)
        #expect(all.seen == ["a", "b", "c", "d"])
    }

    @Test func whatLiesUnderTheTopicIsOnScreenButNotSeen() {
        let some = shown(from: 20, to: 420, coveredAbove: 50)
        #expect(some.rows == 1..<5)
        #expect(some.seen == ["b", "c", "d"])
        #expect(shown(from: 20, to: 420, coveredAbove: 900).seen.isEmpty)
    }

    @Test func whatLiesUnderTheSuggestionsIsOnScreenButNotSeen() {
        let some = shown(from: 20, to: 420, coveredBelow: 140)
        #expect(some.rows == 1..<5)
        #expect(some.seen == ["a", "b", "c"], "60 of the third message show")
        #expect(shown(from: 20, to: 420, coveredBelow: 160).seen == ["a", "b"])
        #expect(shown(from: 20, to: 420, coveredAbove: 50, coveredBelow: 160).seen == ["b"])
    }

    @Test func nothingIsSeenWhereAllOfItIsCovered() {
        #expect(shown(from: 20, to: 420, coveredBelow: 900).seen.isEmpty)
        #expect(shown(from: 20, to: 420, coveredAbove: 300, coveredBelow: 300).seen.isEmpty)
    }

    @Test func aMessageLongerThanTheScreenIsSeenWhenItFillsHalfOfIt() {
        func seen(from top: Double) -> [String] {
            let rows = Self.places([(.message("long"), 2000), (.message("next"), 1000)])
            return shown(rows, from: top, to: top + 500).seen
        }
        #expect(seen(from: 700) == ["long"])
        #expect(seen(from: 1749) == ["long"])
        #expect(seen(from: 1760) == ["next"])
    }

    @Test func theBeginningOfALongMessageUnderTheSuggestionsIsNotTheMessage() {
        let rows = Self.places([(.message("before"), 100), (.message("arrived"), 300)])
        #expect(shown(rows, from: 50, to: 400).seen == ["arrived"])
        #expect(
            shown(rows, from: 50, to: 400, coveredBelow: 216).seen.isEmpty,
            "84 of it show, which is most of what is free but little of the message")
    }

    @Test func theRowsThatShowAreEnough() {
        let some = shown(Array(rows[2..<5]), from: 130, to: 310)
        #expect(some == shown(from: 130, to: 310))
        #expect(some.rows == 2..<4)
        #expect(shown([], from: 0, to: 300) == .none)
    }

    @Test func aRowWithoutHeightDoesNotShow() {
        let mark = Self.places([(.message("a"), 100), (.unread, 0), (.message("b"), 100)])
        #expect(shown(mark, from: 100, to: 300).rows == 2..<3)
    }

    @Test func nothingShowsPastTheEnds() {
        #expect(shown(from: 600, to: 900).rows.isEmpty)
        #expect(shown(from: -500, to: -100) == .none)
    }
}
