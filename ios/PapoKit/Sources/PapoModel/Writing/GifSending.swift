//! Sending a GIF, which goes at once as a message of its own. What is written stays in the field and
//! stays stored.

import Foundation
public import PapoFFI

extension Composer {
    /// Puts `gif` into the outbox, after what was handed over before it, and gives whether it is in there. Nil
    /// when that cannot be told now: sent again, it could arrive twice. It answers the message that is
    /// being answered, which ends with it. That is back when the outbox refuses.
    public func send(_ gif: LibraryGif) async -> FfiAdmissionOutcome? {
        let answered = draft.reply
        reply(to: nil)
        // A message that waits for its files is not in the outbox for minutes, so this goes ahead of it.
        let overtakes = awaitsFiles
        let before = overtakes ? nil : sending
        let handing = Task {
            await before?.value
            return await hand(gif, answering: answered)
        }
        if !overtakes { sending = Task { _ = await handing.value } }
        let outcome = await handing.value
        // Meanwhile the person can have chosen another message to answer.
        if outcome == .notAdmitted, draft.reply == nil { reply(to: answered) }
        return outcome
    }

    private func hand(
        _ gif: LibraryGif, answering reply: MessageDraft.Reply?
    ) async -> FfiAdmissionOutcome? {
        let localId = UUID().uuidString.lowercased()
        do {
            var message = try await gif.message(in: session)
            message.replyTo = reply.map { .remote(id: $0.messageId) }
            message.notifyReply = reply?.notifiesAuthor
            try await session.outgoing().enqueue(
                channelId: channelId, localId: localId, kind: .message(message: message),
                createdAtUs: .unixMicrosecondsNow)
            return .admitted
        } catch {
            // The outbox can have it all the same.
            return try? await session.outgoing().reconcileAdmission(localId: localId)
        }
    }
}

extension LibraryGif {
    /// GIPHY's goes as its link, which the server shows as the GIF, and an own copy as a file.
    fileprivate func message(in session: FfiSession) async throws -> FfiOutgoingMessage {
        switch self {
        case .giphy(let gif):
            return try gifMessage(gif: gif)
        case .own(let gif):
            let file = try await session.selectOwnedGif(id: gif.id)
            return FfiOutgoingMessage(
                content: "", replyTo: nil, embeds: [], attachments: [file], gif: nil, emoji: [],
                notifyReply: nil)
        }
    }
}
