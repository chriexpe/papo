//! This account's reactions: adding one to a message or taking it back, and what becomes of it. It
//! goes through the outbox like any change, but holds nothing back when it fails. The count under a
//! message is always the server's.

import Foundation
public import Observation
public import PapoFFI

extension MessageRow.Reaction {
    /// Nil when nobody reacted with it any more, or when it cannot be told what they reacted with.
    init?(_ total: FfiReactionTotal, own: [FfiOwnReaction]) {
        let emoji: FfiReactionEmoji? =
            switch (total.emojiId, total.unicode) {
            case (let id?, nil): .custom(emojiId: id)
            case (nil, let glyph?) where !glyph.isEmpty: .unicode(glyph: glyph)
            default: nil
            }
        guard let emoji, let count = total.count, count > 0 else { return nil }
        self.emoji = emoji
        self.count = count
        isOwn = own.contains { $0.emojiId == total.emojiId && $0.unicode == total.unicode }
    }
}

/// The account may not react there, or that is not known at the moment, as without a connection.
public struct ReactionNotAllowed: Error {}

extension FfiSession {
    /// Adds a reaction to a message, or takes it back when it is the account's already. Does nothing
    /// while an earlier change of the same one waits for the server. Throws `ReactionNotAllowed`, or
    /// what kept the outbox from taking it; asking again is safe.
    public func toggleReaction(_ emoji: FfiReactionEmoji, on row: MessageRow) async throws {
        try await changeReaction(emoji, on: row) { isOwn in !isOwn }
    }

    /// Adds a reaction to a message, and leaves it there when it is the account's already. Otherwise
    /// as `toggleReaction`.
    public func addReaction(_ emoji: FfiReactionEmoji, on row: MessageRow) async throws {
        try await changeReaction(emoji, on: row) { _ in true }
    }

    /// `wanted` says from whether the reaction is the account's whether it shall be.
    private func changeReaction(
        _ emoji: FfiReactionEmoji, on row: MessageRow, _ wanted: (_ isOwn: Bool) -> Bool
    ) async throws {
        guard !row.isUnsent, let message = row.message,
            let channelId = message.snapshot().channelId
        else { return }
        // Read now, since the row may have been drawn before the last change arrived.
        let shown = try await messagePresentation(message: message, pinned: nil)
        let chip = shown.reactions.first { $0.emoji == emoji }
        let isOwn = chip?.mine == true
        let isWanted = wanted(isOwn)
        guard chip?.waiting != true, isWanted != isOwn else { return }
        guard chip?.canToggle ?? shown.actions.react else { throw ReactionNotAllowed() }
        _ = try await reactions().set(
            intent: FfiReactionIntent(
                channelId: channelId, message: .remote(id: row.id), emoji: emoji,
                add: isWanted, localId: UUID().uuidString.lowercased(),
                atUs: .unixMicrosecondsNow))
    }
}

/// The reactions of one account that the server has not answered yet, and those it did not take.
@MainActor
@Observable
public final class OwnReactions {
    fileprivate struct Change: Hashable {
        let messageId: String
        let emoji: FfiReactionEmoji
    }

    private var waiting: Set<Change> = []

    /// How many times reactions did not go, by their channel. The screen that shows the channel says
    /// so when its number grows.
    public private(set) var refusals: [String: Int] = [:]

    public init() {}

    /// Whether adding this reaction or taking it back is still on its way.
    public func isWaiting(_ emoji: FfiReactionEmoji, on messageId: String) -> Bool {
        waiting.contains(Change(messageId: messageId, emoji: emoji))
    }

    /// Follows them until the session ends or the task is cancelled. One that failed, or that nobody
    /// answered, is forgotten here: nothing else would ever remove it, and trying it again is only
    /// another tap.
    func follow(_ session: FfiSession) async throws {
        defer { waiting = [] }
        try await session.followOutbox { operations in
            let waiting = Set(operations.compactMap(\.waitingReaction))
            if self.waiting != waiting { self.waiting = waiting }
            for reaction in try await session.outgoing().unresolvedReactions() {
                // Refused only when it was replaced just now. What became of that one is told next.
                guard (try? await session.discardUnsent(localId: reaction.id)) != nil else {
                    continue
                }
                self.refusals[reaction.channelId, default: 0] += 1
            }
        }
    }
}

extension FfiOperation {
    /// As the SDK decides whether a chip waits.
    fileprivate var waitingReaction: OwnReactions.Change? {
        guard state == .queued || state == .sending,
            case .reaction(.remote(let messageId), let emojiId, let unicode, _) = kind
        else { return nil }
        let emoji =
            emojiId.map { FfiReactionEmoji.custom(emojiId: $0) }
            ?? unicode.map { .unicode(glyph: $0) }
        return emoji.map { OwnReactions.Change(messageId: messageId, emoji: $0) }
    }
}
