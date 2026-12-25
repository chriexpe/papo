import Foundation
import Testing

@testable import PapoModel

@Suite struct ReplySwipeTests {
    @Test func onlyAFingerThatMovesMoreLeftThanUpOrDownSwipesAMessage() {
        #expect(ReplySwipe.begins(rightward: -10, downward: 0))
        #expect(ReplySwipe.begins(rightward: -10, downward: 9))
        #expect(!ReplySwipe.begins(rightward: -10, downward: -11))
        #expect(!ReplySwipe.begins(rightward: -10, downward: 10))
        #expect(!ReplySwipe.begins(rightward: 10, downward: 0))
        #expect(!ReplySwipe.begins(rightward: 0, downward: 0))
    }

    @Test func theMessageFollowsTheFingerAsFarAsItGoes() {
        var swipe = ReplySwipe()
        let distances = [-30, -88, -200, -10, 40].map { rightward in
            _ = swipe.follow(rightward: rightward)
            return swipe.distance
        }
        #expect(distances == [30, 88, 88, 10, 0])
    }

    @Test func lettingGoAnswersOnlyPastTheReach() {
        var swipe = ReplySwipe()
        _ = swipe.follow(rightward: -63)
        #expect(!swipe.answers)
        _ = swipe.follow(rightward: -64)
        #expect(swipe.answers)
        _ = swipe.follow(rightward: -200)
        #expect(swipe.answers)
        _ = swipe.follow(rightward: -20)
        #expect(!swipe.answers)
    }

    @Test func theReachIsToldEveryTimeTheFingerPassesIt() {
        var swipe = ReplySwipe()
        let passed = [-40, -70, -80, -200, -50, -64].map { swipe.follow(rightward: $0) }
        #expect(passed == [false, true, false, false, false, true])
    }

    @Test func theShareGrowsUntilTheReach() {
        var swipe = ReplySwipe()
        #expect(swipe.share == 0)
        _ = swipe.follow(rightward: -32)
        #expect(swipe.share == 0.5)
        _ = swipe.follow(rightward: -80)
        #expect(swipe.share == 1)
    }
}
