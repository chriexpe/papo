//! The days that a date filter means, for whoever writes them.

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
