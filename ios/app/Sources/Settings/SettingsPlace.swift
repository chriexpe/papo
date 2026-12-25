//! The pages of Papo's settings, and the rows on them that the search leads to.

import Foundation

enum SettingsPlace: Hashable {
    case you, privacy, blockedPeople, sessions, conversations

    var name: String {
        switch self {
        case .you: String(localized: "You")
        case .privacy: String(localized: "Privacy and security")
        case .blockedPeople: String(localized: "Blocked people")
        case .sessions: String(localized: "Active sessions")
        case .conversations: String(localized: "Conversations")
        }
    }
}

/// One row of a page. Each is on its page as `settingsRow`, which the search needs to find it.
enum Setting: Hashable, CaseIterable {
    case blockedPeople, sessions, changePassword, signOut
    case showsHourglass

    var place: SettingsPlace {
        switch self {
        case .blockedPeople, .sessions, .changePassword, .signOut: .privacy
        case .showsHourglass: .conversations
        }
    }

    var name: String {
        switch self {
        case .blockedPeople: SettingsPlace.blockedPeople.name
        case .sessions: SettingsPlace.sessions.name
        case .changePassword: String(localized: "Change password")
        case .signOut: String(localized: "Sign out")
        case .showsHourglass: String(localized: "Unread hourglass")
        }
    }

    /// What it does, under the name. Nil where the name says it all.
    var line: String? {
        switch self {
        case .blockedPeople, .sessions, .changePassword, .signOut: nil
        case .showsHourglass: String(localized: "Blocks of skipped messages")
        }
    }
}
