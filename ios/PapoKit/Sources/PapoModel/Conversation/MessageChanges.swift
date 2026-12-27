//! Changing a message that the server has: its text, or deleting it. A change goes through the
//! outbox, so it also waits for a connection and survives a restart. How far it has come is for the
//! message's row to say.

import Foundation
public import PapoFFI

public enum ChangeState: Equatable, Sendable {
    /// Waiting for a connection, or on its way.
    case underWay
    /// Refused, or nobody answered. It holds back everything that is sent in the conversation
    /// afterwards, until it is tried again or dismissed with `FfiSession.discardUnsent`.
    case failed
}

extension MessageRow {
    /// Nil when this device is not deleting the message.
    public var deletion: ChangeState? {
        guard case .delete = pending?.kind else { return nil }
        return pending?.changeState
    }

    /// Nil when this device has not edited the message, or the server has the edit.
    public var edit: ChangeState? {
        guard case .edit = pending?.kind else { return nil }
        return pending?.changeState
    }
}

extension FfiOperation {
    fileprivate var changeState: ChangeState? {
        switch state {
        case .preparing, .queued, .sending, .sent: .underWay
        case .failed, .unknown: .failed
        case .unsupported: nil
        }
    }
}

extension FfiSession {
    /// Has the outbox delete a message for everyone. Throws when the outbox did not take it, or when
    /// that cannot be told: asking again is safe either way.
    public func delete(messageId: String, channelId: String) async throws {
        try await change(channelId, .delete(target: .remote(id: messageId)))
    }

    /// Has the outbox replace a message's text, as `DraftText.wireText` has it, and the cards that were
    /// written for it, unless `cards` is nil. What else the message holds stays. Throws as `delete` does.
    func edit(
        messageId: String, channelId: String, text: String, cards: [FfiEmbedInput]? = nil
    ) async throws {
        try await change(
            channelId, .edit(target: .remote(id: messageId), content: text, embeds: cards))
    }

    private func change(_ channelId: String, _ kind: FfiOperationKind) async throws {
        let localId = UUID().uuidString.lowercased()
        do {
            try await outgoing().enqueue(
                channelId: channelId, localId: localId, kind: kind,
                createdAtUs: .unixMicrosecondsNow)
        } catch {
            let outcome = try await outgoing().reconcileAdmission(localId: localId)
            guard outcome == .admitted else { throw error }
        }
    }

    /// Tries a failed change again. It may have gone through already, which does no harm.
    public func changeAgain(localId: String) async throws {
        try await outgoing().retry(localId: localId, decision: .acceptPossibleDuplicate)
    }
}
