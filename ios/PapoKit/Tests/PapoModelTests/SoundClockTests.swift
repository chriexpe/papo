import Foundation
import Testing

@testable import PapoModel

@Suite struct SoundClockTests {
    private let american = Locale(identifier: "en_US")

    private func clock(_ place: Double, of length: Double) -> SoundClock {
        SoundClock(placeSeconds: place, lengthSeconds: length)
    }

    @Test func theTimesCountFullSeconds() {
        #expect(clock(0, of: 12).place(in: american) == "0:00")
        #expect(clock(9.99, of: 12).place(in: american) == "0:09")
        #expect(clock(61, of: 754.2).place(in: american) == "1:01")
        #expect(clock(61, of: 754.2).length(in: american) == "12:34")
    }

    /// Both times are as wide from the start.
    @Test func aLongSoundCountsHoursFromTheStart() {
        #expect(clock(5, of: 3725).place(in: american) == "0:00:05")
        #expect(clock(5, of: 3725).length(in: american) == "1:02:05")
    }

    @Test func aLengthAloneIsWrittenTheSameWay() {
        #expect(SoundClock.length(ofSeconds: 754, in: american) == "12:34")
        #expect(SoundClock.length(ofSeconds: 3725, in: american) == "1:02:05")
    }

    @Test func aFingerLeadsToItsShareOfTheSound() {
        #expect(clock(3, of: 12).moved(toShare: 0.5) == clock(6, of: 12))
        #expect(clock(3, of: 12).share == 0.25)
    }

    @Test func nothingLeadsOutOfTheSound() {
        #expect(clock(3, of: 12).moved(bySeconds: -5).placeSeconds == 0)
        #expect(clock(9, of: 12).moved(bySeconds: 5).placeSeconds == 12)
        #expect(clock(3, of: 12).moved(toShare: 1.4).placeSeconds == 12)
        #expect(clock(3, of: 12).moved(toShare: -1).placeSeconds == 0)
        #expect(clock(3, of: 0).share == 0)
    }
}
