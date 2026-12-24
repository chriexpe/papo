import PapoFFI
import Testing

@testable import PapoModel

/// A list 600 points high, of rows that are 100 each: 62 covered on top, 84 at the bottom.
@Suite struct ListAnchorTests {
    private var room = ListRoom(
        height: 600, coveredTop: 62, coveredBottom: 84, rowsTop: 54, contentEnd: 62)
    private var rows = MeasuredRows(ids: [], heights: [])
    private var offset = 0.0
    private var anchor = ListAnchor(opening: .newest, followsNewest: true)

    /// The offset at which the last row rests on the composer.
    private var end: Double { room.contentEnd + room.coveredBottom - 600 }

    private mutating func show(_ numbers: Range<Int>, unmeasured: Set<Int> = []) {
        rows = MeasuredRows(
            ids: numbers.map { .message("\($0)") },
            heights: numbers.map { unmeasured.contains($0) ? nil : 100 })
        room.contentEnd = 54 + 100 * Double(numbers.count) + 8
    }

    /// One frame, as the list on screen takes it.
    @discardableResult
    private mutating func frame(
        _ motion: ListAnchor.Motion = .still, seconds: Double = 1.0 / 60, atOnce: Bool = false
    ) -> Bool {
        let next = anchor.offset(
            after: seconds, from: offset, motion, in: room, rows, atOnce: atOnce)
        if let next { offset = next }
        return next != nil
    }

    /// Frames until the list rests; gives how many it took.
    @discardableResult
    private mutating func rest() -> Int {
        var frames = 0
        while frame() { frames += 1 }
        return frames
    }

    /// A list that opened a while ago.
    private mutating func open(
        _ numbers: Range<Int>, at place: ListPlace = .newest, followsNewest: Bool = true
    ) {
        anchor = ListAnchor(opening: place, followsNewest: followsNewest)
        show(numbers)
        frame()
        frame(seconds: 2)
    }

    private mutating func drag(to offset: Double) {
        self.offset = offset
        frame(.byHand)
    }

    /// How far the top of a message is under the bar.
    private func top(of number: Int) -> Double {
        54 + 100 * Double(rows.ids.firstIndex(of: .message("\(number)"))!) - offset - 62
    }

    @Test mutating func aListOpensAtTheNewestMessageInItsFirstFrame() {
        show(0..<50, unmeasured: Set(0..<50))
        #expect(!anchor.hasOpened)
        frame()
        #expect(offset == end && anchor.hasOpened)
        #expect(anchor.isAtEnd(at: offset, in: room))
        room.coveredBottom = 133
        frame()
        #expect(offset == end && anchor.isOpening, "the page is still coming in")
    }

    @Test mutating func aShortListStartsUnderTheBar() {
        open(0..<2)
        #expect(offset == -62 && anchor.isAtEnd(at: offset, in: room))
    }

    @Test mutating func aListOpensAtAMessageOnceTheRowsAboveItAreMeasured() {
        anchor = ListAnchor(opening: .message("20"), followsNewest: false)
        show(0..<50, unmeasured: [3])
        frame()
        #expect(!anchor.hasOpened && offset == 0)
        show(0..<50)
        frame()
        #expect(top(of: 20) == 0 && anchor.hasOpened)
        #expect(!anchor.isAtEnd(at: offset, in: room))
    }

    @Test mutating func aListWhoseMessageIsGoneOpensAtItsEnd() {
        open(0..<50, at: .message("gone"), followsNewest: false)
        #expect(offset == end)
    }

    @Test mutating func newMessagesAndTheKeyboardAreFollowedAtTheEnd() {
        open(0..<50)
        show(0..<51)
        frame()
        #expect(offset < end && anchor.isAtEnd(at: offset, in: room) && !anchor.isTravelling)
        #expect(rest() > 3)
        #expect(offset == end)
        room.coveredBottom = 400
        rest()
        #expect(offset == end)
    }

    @Test mutating func theEndOfAFarWindowIsNotFollowed() {
        open(0..<50, at: .message("20"), followsNewest: false)
        drag(to: end)
        frame()
        #expect(anchor.isAtEnd(at: offset, in: room))
        let place = offset
        show(0..<100)
        rest()
        #expect(offset == place && !anchor.isAtEnd(at: offset, in: room))
    }

    @Test mutating func olderMessagesComeInAboveWithoutAMove() {
        open(50..<100)
        drag(to: 130)
        let before = top(of: 53)
        show(0..<100)
        frame()
        #expect(top(of: 53) == before)
        #expect(rest() == 0)
    }

    @Test mutating func rowsThatAreMeasuredOneAfterAnotherMoveNothing() {
        open(50..<100)
        drag(to: 130)
        let before = top(of: 53)
        let place = offset
        show(0..<100, unmeasured: Set(0..<20))
        frame()
        #expect(offset == place, "nobody knows yet how much came in")
        show(0..<100)
        frame()
        #expect(top(of: 53) == before)
    }

    @Test mutating func theRowsBeingReadGoAlongWithTheKeyboard() {
        open(0..<50)
        drag(to: 2000)
        room.coveredBottom = 384
        rest()
        #expect(offset == 2300)
        room.coveredBottom = 84
        rest()
        #expect(offset == 2000)
    }

    @Test mutating func nothingMovesTheListWhileAFingerOrMomentumDoes() {
        open(0..<50)
        drag(to: 1000)
        show(0..<60)
        #expect(!frame(.byHand) && !frame(.byItself))
        #expect(!frame(), "it stays with what showed when it came to rest")
    }

    @Test mutating func aScrollByVoiceOverIsNotTakenBack() {
        open(0..<50)
        offset -= 440
        #expect(!frame())
        #expect(!anchor.isAtEnd(at: offset, in: room))
        let place = offset
        show(0..<51)
        rest()
        #expect(offset == place)
    }

    @Test mutating func aListGoesWhereItIsSentAndStaysThere() {
        open(0..<200)
        anchor.go(to: .message("20"))
        frame()
        #expect(anchor.isTravelling && top(of: 20) < 0)
        #expect(rest() < 60)
        #expect(top(of: 20) == 0 && !anchor.isTravelling)
        show(0..<201)
        #expect(!frame())

        anchor.go(to: .newest)
        rest()
        #expect(offset == end)
        show(0..<202)
        rest()
        #expect(offset == end)
    }

    @Test mutating func aMessageThatTheListGoesToStopsBelowWhatLiesOverTheRows() {
        open(0..<200)
        anchor.covered = 160
        anchor.go(to: .message("20"))
        frame()
        anchor.covered = 44
        rest()
        #expect(top(of: 20) == 44, "the topic folded on the way, and the other pill stayed")
        anchor.covered = 0
        show(0..<201)
        #expect(!frame() && top(of: 20) == 44, "what goes away over the rows moves none")
    }

    @Test mutating func aListOpensAtAMessageBelowWhatLiesOverTheRows() {
        anchor = ListAnchor(opening: .message("20"), followsNewest: false)
        anchor.covered = 44
        show(0..<50)
        frame()
        room.coveredBottom = 133
        frame()
        #expect(top(of: 20) == 44, "the bar at the bottom went, and the message stays at the top")
        frame(seconds: 2)
        anchor.covered = 0
        show(0..<51)
        rest()
        #expect(top(of: 20) == 44)
    }

    @Test mutating func aFingerEndsTheWayAndMomentumDoesNot() {
        open(0..<200)
        anchor.go(to: .message("20"))
        #expect(frame(.byItself))
        #expect(!frame(.byHand) && !anchor.isTravelling)
        #expect(rest() == 0)
    }

    @Test mutating func withReducedMotionTheListIsThereAtOnce() {
        open(0..<200)
        anchor.go(to: .message("20"))
        frame(atOnce: true)
        #expect(top(of: 20) == 0 && !anchor.isTravelling)
    }

    @Test mutating func aMessageThatIsGoneEndsTheWayToIt() {
        open(0..<200)
        drag(to: 5000)
        anchor.go(to: .message("gone"))
        rest()
        #expect(!anchor.isTravelling && offset == 5000)
    }

    @Test mutating func theRowThatHeldThePlaceMayGo() {
        open(0..<50)
        drag(to: 1000)
        show(0..<10)
        rest()
        #expect(offset == end)
    }
}
