//! A server's own emoji: what their pictures are, by the ID that messages and reactions name.
//! Which names in a text mean one is the SDK's.

public import Observation
public import PapoFFI

/// The emoji of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class CustomEmojis {
    /// In the server's order. Empty also as long as the SDK does not know them.
    public private(set) var all: [FfiCustomEmoji] = []
    private var byId: [String: FfiCustomEmoji] = [:]
    private var byName: [String: FfiCustomEmoji] = [:]
    private var catalog: FfiEmojiCatalog?

    /// Whether the SDK has said which there are.
    public var isLoaded: Bool { catalog != nil }

    public init() {}

    /// Nil when the server has no such emoji, or the SDK does not know them yet.
    public subscript(id: String) -> FfiCustomEmoji? { byId[id] }

    /// The one that this name means, without colons.
    func named(_ name: String) -> FfiCustomEmoji? { byName[name] }

    /// How a text names an emoji. Nil for one that the server does not have any more.
    public func written(_ emoji: FfiReactionEmoji) -> String? {
        switch emoji {
        case .unicode(let glyph): glyph
        case .custom(let id): self[id].map { ":\($0.name):" }
        }
    }

    /// A message's text as written, with the names that mean one of these emoji found in it. For a
    /// message that comes without its parsed text.
    func parse(_ text: String) -> FfiContent {
        catalog?.parse(source: text) ?? parseMessageContent(source: text)
    }

    /// The server's emoji and those that every device has whose name fits, in English or in
    /// Portuguese, the best ones first.
    func search(_ query: String, limit: UInt32) -> [FfiReactionEmoji] {
        find(query, limit: limit).map(\.emoji)
    }

    /// As `search`, with what else is known of each.
    func find(_ query: String, limit: UInt32) -> [FfiEmojiSuggestion] {
        catalog?.search(query: query, limit: limit)
            ?? searchUnicodeEmoji(query: query, limit: limit)
    }

    /// Follows the session's emoji until it ends or the task is cancelled. When the server cannot
    /// list them, the last ones stay.
    public func follow(_ session: FfiSession) async throws {
        try await PapoModel.follow(try await session.observeEmojiCatalog()) { update in
            guard case .ready(let catalog) = update else { return }
            self.catalog = catalog
            all = catalog.snapshot().emojis
            byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            byName = Dictionary(all.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
}

extension FfiEmojiCatalogSubscription: SdkSubscription {}

extension FfiEmojiSuggestion {
    var emoji: FfiReactionEmoji {
        switch self {
        case .custom(let emoji): .custom(emojiId: emoji.id)
        case .unicode(let emoji): .unicode(glyph: emoji.glyph)
        }
    }

    /// What it is called between two colons.
    var name: String {
        switch self {
        case .custom(let emoji): emoji.name
        case .unicode(let emoji): emoji.code
        }
    }
}
