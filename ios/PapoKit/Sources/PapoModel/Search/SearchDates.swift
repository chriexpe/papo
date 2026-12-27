//! The days that a date filter means, for whoever writes them, and the question for one of them.

public import Foundation
public import PapoFFI

extension FfiSearchDate {
    /// Its first day, at midnight in Greenwich: write it in that time zone, or it may be the day
    /// before.
    public var firstDay: Date? {
        let day =
            switch self {
            case .day(let day): day
            case .month(let year, let month): String(format: "%04d-%02d-01", year, month)
            case .year(let year): String(format: "%04d-01-01", year)
            }
        return try? Date(day, strategy: .iso8601.year().month().day())
    }
}

/// Which day a filter means that is being written.
public struct DayQuestion: Identifiable, Sendable {
    let filter: FfiSearchFilter
    /// The one that `filter` was read in.
    let text: SearchText

    public var keyword: FfiSearchKeyword { filter.keyword }
    public var id: FfiSearchKeyword { keyword }
}

extension FfiSearchKeyword {
    /// Whether its values are days.
    public var isDate: Bool {
        switch self {
        case .before, .after, .during: true
        case .from, .in, .has, .mentions: false
        }
    }
}

extension Date {
    /// The day that it is in `timeZone`, as the SDK writes it.
    func written(in timeZone: TimeZone) -> String {
        formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }
}
