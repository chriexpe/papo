//! The cards of the message being written, and those of a message that was sent.

import Foundation
public import PapoFFI

extension Composer {
    /// The rules that the cards break, for which the message cannot be sent.
    public var cardIssues: [FfiEmbedInputIssue] {
        draft.cards.issues(files: draft.attachments)
    }

    /// The files that a card can show.
    public var filesForCards: [DraftAttachment] {
        draft.attachments.filter { file in
            // The kinds that a server takes. What is in the file, it finds out itself.
            let ending = NSString(string: file.name).pathExtension.lowercased()
            return !file.options.isSpoiler
                && ["png", "jpg", "jpeg", "webp", "gif"].contains(ending)
        }
    }
}

extension MessageRow {
    /// The cards that a change of this device gives the message, while that has not settled.
    var changedCards: [FfiEmbedInput]? {
        guard case .edit(_, _, let changed) = pending?.kind else { return nil }
        return changed
    }

    /// Whether it is an own message with cards that can be written anew. Not when one of them would lose
    /// something: the server keeps what it copied of a card's pictures to itself.
    var hasWrittenCards: Bool { writtenInputs != nil }

    /// Its cards, with a change that is still on its way. Nil where `hasWrittenCards` says no.
    @MainActor
    public var writtenCards: [WrittenCard]? { writtenInputs?.map { WrittenCard($0) } }

    /// Whether the message has a card that somebody wrote, also one that cannot be written anew.
    var hasCustomCards: Bool { embeds.contains { $0.sourceType == "custom" } }

    fileprivate var writtenInputs: [FfiEmbedInput]? {
        guard isOwn, !embeds.isEmpty else { return nil }
        let inputs =
            if let changed = changedCards {
                changed
            } else {
                (try? message?.editableCustomEmbeds()) ?? []
            }
        return inputs.isEmpty ? nil : inputs
    }
}

/// The cards of a message were changed elsewhere since the person began to change them.
public struct CardsChangedMeanwhile: Error {}

extension FfiSession {
    /// Has the outbox replace the cards that were written for a message, and leave its text as it is `now`.
    /// `before` is the message whose cards the person began with. The cards of its links are the server's
    /// and stay. Throws `CardsChangedMeanwhile`, or as `delete` does.
    @MainActor
    public func replaceCards(
        of before: MessageRow, now: MessageRow, with cards: [WrittenCard], channelId: String
    ) async throws {
        guard now.writtenInputs == before.writtenInputs else { throw CardsChangedMeanwhile() }
        try await edit(
            messageId: now.id, channelId: channelId, text: now.wireText,
            cards: cards.map { $0.input(files: []) })
    }
}
