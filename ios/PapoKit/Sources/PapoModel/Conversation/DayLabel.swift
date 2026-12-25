//! What a day heading in a conversation says.

public import Foundation

public enum DayLabel: Equatable, Sendable {
    case today
    case yesterday
    /// The day's midnight in Greenwich. Write it in that time zone, or it may name the day before.
    case date(Date)

    /// `day` counts from 1 January 1970, as `TimelineRow` gives it: a date on the calendar, not a
    /// moment. `calendar` says in which time zone `now` is.
    public init(day: Int64, now: Date, calendar: Calendar = .current) {
        self =
            switch Self.day(of: now, calendar) - day {
            case 0: .today
            case 1: .yesterday
            default: .date(Date(timeIntervalSince1970: Double(day) * Self.secondsPerDay))
            }
    }

    /// The day of a moment where the person is.
    public init(of moment: Date, now: Date, calendar: Calendar = .current) {
        self.init(day: Self.day(of: moment, calendar), now: now, calendar: calendar)
    }

    private static let secondsPerDay = 86_400.0

    /// The day of `moment` in the time zone of `calendar`.
    static func day(of moment: Date, _ calendar: Calendar) -> Int64 {
        let there = Double(calendar.timeZone.secondsFromGMT(for: moment))
        return Int64(((moment.timeIntervalSince1970 + there) / secondsPerDay).rounded(.down))
    }
}
