//! One session's roles, in the SDK's order.

public import Observation
public import PapoFFI

/// The roles of one exact session's server. Another session gets a fresh list.
@MainActor
@Observable
public final class RoleList {
    public private(set) var roles: [FfiRoleLabel] = []

    init() {}

    /// Follows the session's roles until it ends or the task is cancelled. A new call starts again
    /// from the current ones.
    func follow(_ session: FfiSession) async throws {
        let subscription = session.observeRoles()
        roles = subscription.snapshot().items
        try await PapoModel.follow(subscription) { update in
            try self.roles.apply(update.diffs.map(\.listEdit))
        }
    }
}
