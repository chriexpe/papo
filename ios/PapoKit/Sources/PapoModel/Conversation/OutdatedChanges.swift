//! Changes of messages that failed and that no row can tell of any more. They would hold back
//! everything that is sent in their conversation afterwards, and nobody could see why.

import PapoFFI

extension FfiSession {
    /// Forgets such changes as they come up, until the session ends or the task is cancelled.
    func dropOutdatedChanges() async throws {
        try await PapoModel.follow(outgoing().observe()) { outbox in
            for change in outbox.outdatedChanges {
                // Refused only when it is tried again just now. The next image tells how that went.
                try? await self.discardUnsent(localId: change.id)
            }
        }
    }
}

extension FfiOutgoingSnapshot {
    var outdatedChanges: [FfiOperation] {
        operations.enumerated().filter { index, change in
            guard let messageId = change.changedMessage,
                change.state == .failed || change.state == .unknown
            else { return false }
            // Its row shows only the newest change, which also says what the person wants now.
            let isReplaced = operations[(index + 1)...].contains {
                $0.changedMessage == messageId
            }
            return isReplaced || change.isEditOfNothing
        }.map(\.element)
    }
}

extension FfiOperation {
    /// Nil when it changes no message.
    fileprivate var changedMessage: String? {
        switch kind {
        case .edit(.remote(let id), _, _), .delete(.remote(let id)): id
        default: nil
        }
    }

    /// Whether the message was deleted before its edit arrived.
    fileprivate var isEditOfNothing: Bool {
        if case .edit = kind { failure == .rejected(status: 404) } else { false }
    }
}
