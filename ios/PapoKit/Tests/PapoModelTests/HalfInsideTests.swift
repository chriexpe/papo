import Foundation
import Testing

@testable import PapoModel

@Suite struct HalfInsideTests {
    private let screen = CGRect(x: 0, y: 100, width: 400, height: 600)

    private func picture(at y: CGFloat, height: CGFloat = 200) -> CGRect {
        CGRect(x: 60, y: y, width: 300, height: height)
    }

    @Test func aPictureCountsFromTheHalfThatShows() {
        #expect(picture(at: 300).isHalfInside(screen))
        #expect(picture(at: 0).isHalfInside(screen))
        #expect(!picture(at: -1).isHalfInside(screen))
        #expect(picture(at: 600).isHalfInside(screen))
        #expect(!picture(at: 601).isHalfInside(screen))
        #expect(!picture(at: 900).isHalfInside(screen))
    }

    @Test func whatIsHigherThanTheScreenCountsOnlyIfHalfOfItFits() {
        #expect(picture(at: 0, height: 1200).isHalfInside(screen))
        #expect(!picture(at: 0, height: 1300).isHalfInside(screen))
    }

    @Test func whatHasNoSizeNeverCounts() {
        #expect(!picture(at: 300, height: 0).isHalfInside(screen))
        #expect(!picture(at: 300).isHalfInside(.zero))
    }
}
