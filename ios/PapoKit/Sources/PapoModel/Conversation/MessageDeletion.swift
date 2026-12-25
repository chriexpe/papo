//! Deleting a message that the server has. It goes through the outbox, so it also waits for a
//! connection and survives a restart. How far it has come is for the message's row to say.

import Foundation
public import PapoFFI

public enum DeletionState: Equatable, Sendable {
    /// Waiting for a connection, or on its way.
    case underWay
    /// Refused, or nobody answered. It holds back everything that is sent in the conversation
    /// afterwards, until it is tried again or dismissed with `FfiSession.discardUnsent`.
    case failed
}

extension MessageRow {
    /// Nil when this device is not deleting the message.
    public var deletion: DeletionState? {
        guard let pending, case .delete = pending.kind else { return nil }
        return switch pending.state {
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
        let localId = UUID().uuidString.lowercased()
        do {
            try await outgoing().enqueue(
                channelId: channelId, localId: localId,
                kind: .delete(target: .remote(id: messageId)), createdAtUs: .unixMicrosecondsNow)
        } catch {
            let outcome = try await outgoing().reconcileAdmission(localId: localId)
            guard outcome == .admitted else { throw error }
        }
    }

    /// Tries a failed deletion again. It may have gone through already, which does no harm.
    public func deleteAgain(localId: String) async throws {
        try await outgoing().retry(localId: localId, decision: .acceptPossibleDuplicate)
    }
}
