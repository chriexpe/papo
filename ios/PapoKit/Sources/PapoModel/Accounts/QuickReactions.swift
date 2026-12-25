//! The emoji this account uses most, for a panel of all emoji, and the reactions that a message's
//! menu offers first: the same ones, and common ones where it has not used enough. What counts as
//! use, and the order, are the SDK's.

public import Observation
public import PapoFFI

/// The quick reactions of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class QuickReactions {
    /// As many as fit in a menu's first row, the most used one first. Empty until the SDK read what
    /// it knows of this account.
    public private(set) var emoji: [FfiReactionEmoji] = []
    /// Two rows of a panel, the most used one first. Nothing fills them up.
    public private(set) var mostUsed: [FfiReactionEmoji] = []

    @ObservationIgnored private var usage: [FfiEmojiUsage]?
    /// Says which of the server's emoji are still there.
    @ObservationIgnored private var catalog: FfiEmojiCatalog?

    private static let count: UInt32 = 5
    private static let mostUsedCount = UInt32(2 * EmojiRows.columns)

    public init() {}

    /// Follows what they depend on until the session ends or the task is cancelled. The last ones
    /// stay when that cannot be read.
    func follow(_ session: FfiSession) async throws {
        async let use: Void = followUse(session)
        async let emojis: Void = followCatalog(session)
        _ = try await (use, emojis)
    }

    private func followUse(_ session: FfiSession) async throws {
        let library = try await session.observeExpressions()
        learn(library.snapshot())
        try await PapoModel.follow(library) { self.learn($0) }
    }

    private func followCatalog(_ session: FfiSession) async throws {
        try await PapoModel.follow(try await session.observeEmojiCatalog()) { update in
            guard case .ready(let catalog) = update else { return }
            self.catalog = catalog
            self.rank()
        }
    }

    private func learn(_ update: FfiExpressionUpdate) {
        switch update {
        case .reset(let library): usage = library.emojiUsage
        // The common ones serve as well as none.
        case .fault: usage = usage ?? []
        case .closed: return
        }
        rank()
    }

    private func rank() {
        // Without one of the two they would change in a moment.
        guard let usage, let catalog else { return }
        let ranked = catalog.quickReactions(usage: usage, count: Self.count)
        if ranked != emoji { emoji = ranked }
        mostUsed = catalog.frequent(usage: usage, count: Self.mostUsedCount)
    }
}

extension FfiExpressionSubscription: SdkSubscription {}
