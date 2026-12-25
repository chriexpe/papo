//! What a person can do with a message of theirs that the server does not have. The outbox tries
//! again by itself whenever that is safe.

public import PapoFFI

extension FfiOperation {
    /// How sending again would go.
    public enum Resending: Equatable, Sendable {
        case safe
        /// The message may have arrived already. Ask first, since it could then appear twice.
        case mayDuplicate
    }

    /// Nil when it cannot be sent again: it is still on its way, or a file it needs is gone. Of the
    /// message that it may answer, `MessageRow.resending` knows.
    public var resending: Resending? {
        switch failure {
        case .dependency, .attachmentLost, .attachmentRefused: return nil
        case .rejected, .cancelled, .unsupported, nil: break
        }
        return switch state {
        case .failed: .safe
        case .unknown: .mayDuplicate
        case .preparing, .queued, .sending, .sent, .unsupported: nil
        }
    }
}

extension MessageRow {
    /// How sending the unsent message again would go. Nil when it cannot be sent again, as for an
    /// answer to a message that was deleted before it arrived: the server refuses that each time.
    public var resending: FfiOperation.Resending? {
        if sendState == .refused, case .deleted = reply?.original { return nil }
        return pending?.resending
    }
}

extension FfiSession {
    /// Sends an unsent message again. `accepting` is what the person was told, never more.
    public func sendAgain(localId: String, accepting: FfiOperation.Resending) async throws {
        let decision: FfiRetryDecision =
            switch accepting {
            case .safe: .definiteFailure
            case .mayDuplicate: .acceptPossibleDuplicate
            }
        try await outgoing().retry(localId: localId, decision: decision)
    }

    /// Stops sending a message with files. It stays, and can be sent again or discarded; when all
    /// of it had left already, it may have arrived.
    public func cancelUpload(localId: String) async throws {
        try await outgoing().cancelUpload(localId: localId)
    }

    /// Forgets on this device what did not go: an unsent message, or a change that failed.
    public func discardUnsent(localId: String) async throws {
        try await outgoing().discard(localId: localId)
    }
}
