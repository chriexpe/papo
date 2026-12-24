import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ShownRowsTests {
    /// Four messages under their day, with an unsent one last: 20, then 100 points each.
    private let rows = MeasuredRows(
        ids: [
            .day(before: "a"), .message("a"), .message("b"), .message("c"), .message("d"),
            .unsent("e"),
        ],
        heights: [20, 100, 100, 100, 100, 100])

    private func shown(from top: Double, to bottom: Double, covered: Double = 0) -> ShownRows {
        ShownRows(of: rows, visible: top..<bottom, covered: covered)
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
        let some = shown(from: 20, to: 420, covered: 50)
        #expect(some.rows == 1..<5)
        #expect(some.seen == ["b", "c", "d"])
        #expect(shown(from: 20, to: 420, covered: 900).seen.isEmpty)
    }

    @Test func aMessageLongerThanTheScreenIsSeenWhenItFillsHalfOfIt() {
        func seen(from top: Double) -> [String] {
            let rows = MeasuredRows(
                ids: [.message("long"), .message("next")], heights: [2000, 1000])
            return ShownRows(of: rows, visible: top..<(top + 500), covered: 0).seen
        }
        #expect(seen(from: 700) == ["long"])
        #expect(seen(from: 1749) == ["long"])
        #expect(seen(from: 1760) == ["next"])
    }

    @Test func rowsThatAreNotMeasuredYetDoNotShow() {
        let partly = MeasuredRows(ids: rows.ids, heights: [nil, nil, nil, 100, 100, 100])
        #expect(ShownRows(of: partly, visible: 0..<300, covered: 0).rows == 3..<6)
        let none = MeasuredRows(ids: [], heights: [])
        #expect(ShownRows(of: none, visible: 0..<300, covered: 0) == .none)
    }

    @Test func nothingShowsPastTheEnds() {
        #expect(shown(from: 600, to: 900).rows.isEmpty)
        #expect(shown(from: -500, to: -100) == .none)
    }
}
