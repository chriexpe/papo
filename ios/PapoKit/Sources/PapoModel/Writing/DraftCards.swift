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
    /// Whether it is an own message with cards that can be written anew. Not when one of them would lose
    /// something: the server keeps what it copied of a card's pictures to itself.
    var hasWrittenCards: Bool { writtenInputs != nil }

    /// Its cards, with a change that is still on its way. Nil where `hasWrittenCards` says no.
    @MainActor
    public var writtenCards: [WrittenCard]? { writtenInputs?.map { WrittenCard($0) } }

    private var writtenInputs: [FfiEmbedInput]? {
        guard isOwn, !embeds.isEmpty else { return nil }
        let inputs =
            if case .edit(_, _, let changed?) = pending?.kind {
                changed
            } else {
                (try? message?.editableCustomEmbeds()) ?? []
            }
        return inputs.isEmpty ? nil : inputs
    }
}

extension FfiSession {
    /// Has the outbox replace the cards that were written for a message, and leave its text. The cards of
    /// its links are the server's and stay. Throws as `delete` does.
    @MainActor
    public func replaceCards(
        of message: MessageRow, with cards: [WrittenCard], channelId: String
    ) async throws {
        try await edit(
            messageId: message.id, channelId: channelId, text: message.wireText,
            cards: cards.map { $0.input(files: []) })
    }
}
