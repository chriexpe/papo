//! Changes of messages that failed and that no row can tell of any more. They would hold back
//! everything that is sent in their conversation afterwards, and nobody could see why.

import Observation
import PapoFFI

extension FfiSession {
    /// Forgets those that the outbox shows to be outdated, as they come up, until the session ends
    /// or the task is cancelled.
    func dropOutdatedChanges() async throws {
        try await followOutbox { operations in
            for change in operations.outdatedChanges {
                // Refused only when it is tried again just now. How that went is told next.
                try? await self.discardUnsent(localId: change.id)
            }
        }
    }

    /// Gives what the outbox holds, oldest first, now and after every change of it. An upload that
    /// comes along changes nothing here: the SDK tells of that several times a second.
    @MainActor
    fileprivate func followOutbox(
        _ apply: @MainActor ([FfiOperation]) async throws -> Void
    ) async throws {
        let changes = try await outgoing().observeChanges()
        var operations = try changes.snapshot().operations
        try await apply(operations)
        try await PapoModel.follow(changes) { update in
            guard !update.diffs.isEmpty else { return }
            try operations.apply(update.diffs.map(\.listEdit))
            try await apply(operations)
        }
    }
}

extension ConversationWindow {
    /// Forgets those whose message is gone, which only the history of the conversation knows. It may
    /// go before or after the change failed. An unanswered deletion may even be why it is gone.
    func dropChangesOfDeletedMessages() async throws {
        async let followed: Void = session.followOutbox { operations in
            let failed = operations.failedChanges
            // Every row that changes looks for their messages again.
            if failed.map(\.id) != self.failedChanges.map(\.id) { self.failedChanges = failed }
        }
        for await (_, failed) in Observations({
            (self.timeline.image?.revision, self.failedChanges)
        }) {
            for change in failed {
                guard let messageId = change.changedMessage,
                    case .deleted = await original(messageId)
                else { continue }
                try? await session.discardUnsent(localId: change.id)
            }
        }
        try await followed
    }
}

extension [FfiOperation] {
    var outdatedChanges: [FfiOperation] {
        failedChanges.filter { change in
            // Its row shows only the newest change, which also says what the person wants now.
            let isReplaced =
                last { $0.changedMessage == change.changedMessage }?.id != change.id
            return isReplaced || change.isEditOfNothing
        }
    }

    fileprivate var failedChanges: [FfiOperation] {
        filter { change in
            change.changedMessage != nil && (change.state == .failed || change.state == .unknown)
        }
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
