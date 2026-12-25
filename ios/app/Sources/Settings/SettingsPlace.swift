//! The pages of Papo's settings, and the rows on them that the search leads to.

import Foundation

enum SettingsPlace: Hashable {
    case you, profile, conversations

    var name: String {
        switch self {
        case .you: String(localized: "You")
        case .profile: String(localized: "Profile")
        case .conversations: String(localized: "Conversations")
        }
    }
}

/// One row of a page. Each is on its page as `settingsRow`, which the search needs to find it.
enum Setting: Hashable, CaseIterable {
    case presence
    case photo, banner
    case displayName, statusMessage, about, typingPhrase
    case showsHourglass

    var place: SettingsPlace {
        switch self {
        case .presence: .you
        case .photo, .banner, .displayName, .statusMessage, .about, .typingPhrase: .profile
        case .showsHourglass: .conversations
        }
    }

    var name: String {
        switch self {
        case .presence: String(localized: "Presence")
        case .photo: String(localized: "Photo")
        case .banner: String(localized: "Banner")
        case .displayName: String(localized: "Display name")
        case .statusMessage: String(localized: "Status message")
        case .about: String(localized: "About you")
        case .typingPhrase: String(localized: "Typing phrase")
        case .showsHourglass: String(localized: "Unread hourglass")
        }
    }

    /// What it does, under the name. Nil where the name says it all.
    var line: String? {
        switch self {
        case .presence: String(localized: "Available, away or busy")
        case .photo: String(localized: "The picture beside your name")
        case .banner: String(localized: "The wide picture at the top of your profile")
        case .displayName, .statusMessage, .about, .typingPhrase: nil
        case .showsHourglass: String(localized: "Blocks of skipped messages")
        }
    }
}
