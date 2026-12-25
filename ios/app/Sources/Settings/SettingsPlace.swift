//! The pages of Papo's settings, and the rows on them that the search leads to.

import Foundation

enum SettingsPlace: Hashable {
    case you, appearance, background, highlights, conversations

    var name: String {
        switch self {
        case .you: String(localized: "You")
        case .appearance: String(localized: "Appearance")
        case .background: String(localized: "Background colour")
        case .highlights: String(localized: "Message highlights")
        case .conversations: String(localized: "Conversations")
        }
    }
}

/// One row of a page. Each is on its page as `settingsRow`, which the search needs to find it.
enum Setting: Hashable, CaseIterable {
    case theme, accent, background, highlights, messageSpacing, groupsMessages, textSize
    case showsTimes, showsAvatars, showsHourglass

    var place: SettingsPlace {
        switch self {
        case .theme, .accent, .background, .highlights, .messageSpacing, .groupsMessages, .textSize:
            .appearance
        case .showsTimes, .showsAvatars, .showsHourglass: .conversations
        }
    }

    var name: String {
        switch self {
        case .theme: String(localized: "Theme")
        case .accent: String(localized: "Accent")
        case .background: SettingsPlace.background.name
        case .highlights: SettingsPlace.highlights.name
        case .messageSpacing: String(localized: "Message spacing")
        case .groupsMessages: String(localized: "Group consecutive messages")
        case .textSize: String(localized: "Text size")
        case .showsTimes: String(localized: "Show times")
        case .showsAvatars: String(localized: "Show avatars")
        case .showsHourglass: String(localized: "Unread hourglass")
        }
    }

    /// What it does, under the name. Nil where the name says it all.
    var line: String? {
        switch self {
        case .highlights: String(localized: "Colours of mentions and replies")
        case .showsHourglass: String(localized: "Blocks of skipped messages")
        case .theme, .accent, .background, .messageSpacing, .groupsMessages, .textSize, .showsTimes,
            .showsAvatars:
            nil
        }
    }
}
