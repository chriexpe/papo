//! How a search reads and writes dates and the names of its filters, which follow the language that
//! the app shows: a hint such as "11/21" must mean the day that comes of it.

import Foundation
public import PapoFFI

public enum SearchLanguage: Sendable {
    case english
    case portuguese

    /// `localization` is the one that the app shows, as its bundle names it.
    public init(localization: String?) {
        self = localization?.hasPrefix("pt") == true ? .portuguese : .english
    }

    /// What is typed to begin the filter, with its colon. The SDK reads those of both languages.
    public func spelling(of keyword: FfiSearchKeyword) -> String {
        switch (keyword, self) {
        case (.from, .english): "from:"
        case (.from, .portuguese): "de:"
        case (.in, .english): "in:"
        case (.in, .portuguese): "em:"
        case (.has, .english): "has:"
        case (.has, .portuguese): "tem:"
        case (.mentions, _): "mentions:"
        case (.before, .english): "before:"
        case (.before, .portuguese): "antes:"
        case (.after, .english): "after:"
        case (.after, .portuguese): "depois:"
        case (.during, .english): "during:"
        case (.during, .portuguese): "durante:"
        }
    }

    /// `now` is a moment, and `timeZone` says which day that is.
    func calendar(at now: Date, in timeZone: TimeZone) -> FfiSearchCalendar {
        // The SDK counts as the server does, whatever calendar the device shows.
        let today = now.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
        return switch self {
        case .english: FfiSearchCalendar(today: today, order: .monthFirst, words: .english)
        case .portuguese: FfiSearchCalendar(today: today, order: .dayFirst, words: .portuguese)
        }
    }
}
