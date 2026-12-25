//! The pages of Papo's settings, and the rows on them that the search leads to.

import Foundation

enum SettingsPlace: Hashable {
    case you, conversations

    var name: String {
        switch self {
        case .you: String(localized: "You")
        case .conversations: String(localized: "Conversations")
        }
    }
}

/// One row of a page. Each is on its page as `settingsRow`, which the search needs to find it.
enum Setting: Hashable, CaseIterable {
    case showsHourglass

    var place: SettingsPlace {
        switch self {
        case .showsHourglass: .conversations
        }
    }

    var name: String {
        switch self {
        case .showsHourglass: String(localized: "Unread hourglass")
        }
    }

    /// What it does, under the name. Nil where the name says it all.
    var line: String? {
        switch self {
        case .showsHourglass: String(localized: "Blocks of skipped messages")
        }
    }
}
