//! The words of a search: its filters as they are typed and shown, and what was found.

import PapoFFI
import PapoModel
import SwiftUI

extension SearchLanguage {
    /// Of the language that the app shows, which need not be that of the device.
    static var shown: SearchLanguage {
        SearchLanguage(localization: Bundle.main.preferredLocalizations.first)
    }
}

extension FfiSearchKeyword {
    /// What comes after it. Nil for the one that is never offered: the cards cannot show what else a
    /// message has.
    var hint: LocalizedStringKey? {
        switch self {
        case .from, .mentions: "a person"
        case .in: "a channel"
        case .before, .after, .during: "a date: yesterday, 2d, 11/21, nov"
        case .has: nil
        }
    }

    var icon: String {
        switch self {
        case .from: "user"
        case .in: "hash"
        case .has: "search"
        case .mentions: "at"
        case .before, .after, .during: "calendar"
        }
    }
}

extension SettledFilter {
    /// As the field shows it, such as "from: Lia".
    func words(in account: OpenAccount) -> String {
        "\(SearchLanguage.shown.spelling(of: keyword)) \(value.words(in: account))"
    }
}

extension SettledFilter.Value {
    fileprivate func words(in account: OpenAccount) -> String {
        switch self {
        case .person(let id):
            account.people.name(of: id) ?? String(localized: "Someone")
        case .channel(let id):
            "#" + (account.channels.channels.first { $0.id == id }?.name ?? "")
        case .date(let date):
            date.words
        }
    }
}

extension FfiSearchDate {
    /// The day, the month or the year that is meant.
    var words: String {
        guard let first = firstDay else { return "" }
        // Midnight in Greenwich, where everybody is on that day.
        var format = Date.FormatStyle(timeZone: .gmt)
        switch self {
        case .day: format = format.day().month(.abbreviated).year()
        case .month: format = format.month(.wide).year()
        case .year: return String(localized: "All of \(first.formatted(format.year()))")
        }
        return first.formatted(format)
    }
}

extension FfiSearchCount {
    var words: String {
        switch self {
        case .exact(let count): String(localized: "\(Int(count)) results")
        case .atLeast(let count): String(localized: "\(Int(count))+ results")
        }
    }
}

extension FoundMessages {
    /// What became of the search. Nil while that is not known.
    func outcome(during trouble: ConnectionTrouble?) -> String? {
        switch content {
        case .nothing, .searching: nil
        case .hits: count?.words
        case .noMatches: String(localized: "No matching messages.")
        case .failed:
            trouble == nil
                ? String(localized: "Couldn’t search messages. Try again.")
                : String(localized: "Connect to search messages across this server.")
        }
    }
}
