//! What the sections of a panel of all emoji are called, and their icons.

import PapoFFI
import PapoModel
import SwiftUI

extension EmojiSection {
    /// The server's own emoji are under its name. Nil where there is no heading.
    func name(on server: ServerFace) -> String? {
        switch self {
        case .mostUsed: String(localized: "Frequently used")
        case .favorites: String(localized: "Favorites")
        case .server: server.name
        case .category(let category): category.name
        case .found: nil
        }
    }

    /// Nil for the server's, which has a picture of its own, and where there is no button.
    var icon: String? {
        switch self {
        case .mostUsed: "clock"
        case .favorites: "star"
        case .server, .found: nil
        case .category(let category): category.icon
        }
    }
}

extension FfiEmojiCategory {
    fileprivate var name: String {
        switch self {
        case .smileysAndPeople: String(localized: "Smileys and people")
        case .animalsAndNature: String(localized: "Animals and nature")
        case .foodAndDrink: String(localized: "Food and drink")
        case .activities: String(localized: "Activities")
        case .travelAndPlaces: String(localized: "Travel and places")
        case .objects: String(localized: "Objects")
        case .symbols: String(localized: "Symbols")
        case .flags: String(localized: "Flags")
        }
    }

    fileprivate var icon: String {
        switch self {
        case .smileysAndPeople: "smile"
        case .animalsAndNature: "leaf"
        case .foodAndDrink: "cup"
        case .activities: "ball"
        case .travelAndPlaces: "car"
        case .objects: "bulb"
        case .symbols: "heart"
        case .flags: "flag"
        }
    }
}
