//! What a panel of all emoji shows: the ones this account has at hand, the server's own, those that
//! every device has, and what a search finds among them. Which are used most, how a search ranks and
//! the table of emoji are the SDK's.

import Foundation
public import Observation
public import PapoFFI

/// Lives as long as its panel is open.
@MainActor
@Observable
public final class EmojiShelf {
    /// What is searched for. White space alone searches for nothing.
    public var query = ""

    @ObservationIgnored private let emojis: CustomEmojis
    /// As they were when the panel opened: one that is picked or chosen in it moves nothing under the
    /// finger.
    @ObservationIgnored private let mostUsed: [FfiReactionEmoji]
    @ObservationIgnored private let favorites: [FfiReactionEmoji]

    /// More than anybody looks through.
    private static let mostFound: UInt32 = 240

    public init(of account: OpenAccount) {
        emojis = account.emojis
        mostUsed = account.quickReactions.mostUsed
        favorites = account.quickReactions.favorites
    }

    public var isSearching: Bool { !sought.isEmpty }

    private var sought: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What the search finds, or everything while there is none.
    public var rows: EmojiRows {
        var rows = EmojiRows()
        if isSearching {
            rows.append(emojis.search(sought, limit: Self.mostFound), as: .found)
            return rows
        }
        rows.append(mostUsed, as: .mostUsed)
        rows.append(favorites, as: .favorites)
        rows.append(emojis.all.map { .custom(emojiId: $0.id) }, as: .server)
        for (category, emoji) in Self.byCategory { rows.append(emoji, as: .category(category)) }
        return rows
    }

    /// The emoji that every device has. In the order of the iPhone's own keyboard, which is the
    /// desktop's too.
    private static let byCategory: [(FfiEmojiCategory, [FfiReactionEmoji])] = {
        let order: [FfiEmojiCategory] = [
            .smileysAndPeople, .animalsAndNature, .foodAndDrink, .activities, .travelAndPlaces,
            .objects, .symbols, .flags,
        ]
        let emoji = Dictionary(grouping: unicodeEmojis(), by: \.category)
        return order.map { category in
            (category, emoji[category, default: []].map { .unicode(glyph: $0.glyph) })
        }
    }()
}
