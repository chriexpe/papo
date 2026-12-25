import Testing

@testable import PapoModel

@Suite struct JumpGlideTests {
    @Test func aShortWayIsShownFromItsBeginning() throws {
        #expect(try #require(JumpGlide(way: 420, rows: 4, screen: 700)).length == 420)
        #expect(try #require(JumpGlide(way: -420, rows: 4, screen: 700)).length == -420)
    }

    @Test func ofALongWayOnlyTheLastScreenIsShown() throws {
        #expect(try #require(JumpGlide(way: 9000, rows: 90, screen: 700)).length == 700)
        #expect(try #require(JumpGlide(way: -9000, rows: 90, screen: 700)).length == -700)
    }

    @Test(arguments: [(0, 0.3), (1, 0.3), (25, 0.3), (50, 0.6), (67, 0.8), (5000, 0.8)])
    func moreMessagesTakeLongerWithinLimits(rows: Int, seconds: Double) throws {
        let glide = try #require(JumpGlide(way: 1000, rows: rows, screen: 700))
        #expect(abs(glide.seconds - seconds) < 0.005)
    }

    @Test func aListThatIsThereDoesNotMove() {
        #expect(JumpGlide(way: 0.4, rows: 3, screen: 700) == nil)
        #expect(JumpGlide(way: -0.4, rows: 0, screen: 700) == nil)
        // Nothing of the list shows, as behind a keyboard over a small screen.
        #expect(JumpGlide(way: 300, rows: 3, screen: 0) == nil)
    }

    @Test(arguments: [420.0, -420.0])
    func itGoesOneWaySlowsDownAndEndsAtTheTarget(way: Double) throws {
        let glide = try #require(JumpGlide(way: way, rows: 4, screen: 700))
        #expect(glide.ahead(after: 0) == way)
        #expect(glide.ahead(after: glide.seconds) == 0)
        // A frame can come late, also the first one.
        #expect(glide.ahead(after: 60) == 0 && glide.ahead(after: -0.1) == way)

        let ahead = (0...10).map { abs(glide.ahead(after: glide.seconds * Double($0) / 10)) }
        let steps = zip(ahead, ahead.dropFirst()).map { $0 - $1 }
        #expect(steps.allSatisfy { $0 > 0 })
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 > $1 })
    }
}
