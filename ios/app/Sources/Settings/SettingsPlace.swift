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
    case sendsOnReturn, mentionsWhenReplying
    case showsHourglass, showsDescription
    case animatesPictures, videoSpace, cardLinks

    var place: SettingsPlace {
        switch self {
        case .sendsOnReturn, .mentionsWhenReplying, .showsHourglass, .showsDescription,
            .animatesPictures, .videoSpace, .cardLinks:
            .conversations
        }
    }

    var name: String {
        switch self {
        case .sendsOnReturn: String(localized: "Enter to send")
        case .mentionsWhenReplying: String(localized: "Mention when replying")
        case .showsHourglass: String(localized: "Unread hourglass")
        case .showsDescription: String(localized: "Description when opening a channel")
        case .animatesPictures: String(localized: "Animate GIFs and emoji")
        case .videoSpace: String(localized: "Video storage")
        case .cardLinks: String(localized: "Links that have a card")
        }
    }

    /// What it does, under the name. Nil where the name says it all.
    var line: String? {
        switch self {
        case .sendsOnReturn: String(localized: "The keyboard’s return key sends")
        case .showsHourglass: String(localized: "Blocks of skipped messages")
        case .showsDescription: String(localized: "Shows for six seconds")
        case .animatesPictures: String(localized: "Off, a GIF moves only when you open it")
        case .videoSpace:
            String(localized: "Space for videos you’ve watched. Bigger videos still play.")
        case .mentionsWhenReplying, .cardLinks: nil
        }
    }
}
