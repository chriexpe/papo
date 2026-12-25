import Foundation
import Testing

@testable import PapoModel

@Suite struct MuteEndTests {
    /// Three hours behind Greenwich.
    private var saoPaulo: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: -3 * 3600)!
        return calendar
    }

    /// 22:00 on 24 December 2025 in São Paulo, when it is Christmas in Greenwich already.
    private let now = Date(timeIntervalSince1970: 1_766_624_400)

    private func end(after minutes: Double) -> MuteEnd {
        ChannelMute.until(now.addingTimeInterval(minutes * 60)).end(now: now, calendar: saoPaulo)
    }

    @Test func aMuteWithoutAnEndNeverEnds() {
        #expect(ChannelMute.always.end(now: now, calendar: saoPaulo) == .never)
    }

    @Test func theDayIsTheOneWhereThePersonIs() {
        #expect(end(after: 60) == .today(now.addingTimeInterval(3600)))
        #expect(end(after: 119) == .today(now.addingTimeInterval(119 * 60)))
        #expect(end(after: 120) == .tomorrow(now.addingTimeInterval(7200)))
        #expect(end(after: 24 * 60) == .tomorrow(now.addingTimeInterval(24 * 3600)))
    }

    /// After a flight to the west, or when the clock was set back.
    @Test func aDayFurtherAwayIsNamed() {
        #expect(end(after: 48 * 60) == .later(now.addingTimeInterval(48 * 3600)))
    }

    @Test func oneThatIsJustOverIsNotOfYesterday() {
        #expect(end(after: -23 * 60) == .today(now.addingTimeInterval(-23 * 3600)))
    }
}
