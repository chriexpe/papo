import Foundation
import Testing

@testable import PapoModel

@Suite struct DayLabelTests {
    private func calendar(secondsEast: Int) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: secondsEast))
        return calendar
    }

    /// 2 January 1970, half past one in the morning in Greenwich.
    private let now = Date(timeIntervalSince1970: 86_400 + 5400)

    @Test func todayIsTheDayWhereTheReaderIs() throws {
        let greenwich = try calendar(secondsEast: 0)
        #expect(DayLabel(day: 1, now: now, calendar: greenwich) == .today)
        #expect(DayLabel(day: 0, now: now, calendar: greenwich) == .yesterday)

        let west = try calendar(secondsEast: -3 * 3600)
        #expect(DayLabel(day: 0, now: now, calendar: west) == .today)
        #expect(DayLabel(day: -1, now: now, calendar: west) == .yesterday)
    }

    @Test func aMomentIsOnTheDayThatItWasForTheReader() throws {
        // Ten minutes before midnight in Greenwich, and so already the next day further east.
        let late = Date(timeIntervalSince1970: 86_400 - 600)
        #expect(
            DayLabel(of: late, now: now, calendar: try calendar(secondsEast: 0)) == .yesterday)
        #expect(
            DayLabel(of: late, now: now, calendar: try calendar(secondsEast: 3600)) == .today)
    }

    @Test func otherDaysAreTheirDateWhateverTheTimeZone() throws {
        for hours in [-11, 0, 13] {
            let calendar = try calendar(secondsEast: hours * 3600)
            #expect(
                DayLabel(day: 100, now: now, calendar: calendar)
                    == .date(Date(timeIntervalSince1970: 100 * 86_400)))
        }
        // A server's clock may be ahead of this device's.
        let greenwich = try calendar(secondsEast: 0)
        #expect(
            DayLabel(day: 2, now: now, calendar: greenwich)
                == .date(Date(timeIntervalSince1970: 2 * 86_400)))
    }
}
