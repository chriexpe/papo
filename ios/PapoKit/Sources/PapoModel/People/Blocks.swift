//! Whom one account blocks. The server keeps the list, and tells it only to the one who blocks:
//! whether somebody else blocks this account shows when the server refuses something.

public import Observation
public import PapoFFI

/// The blocks of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class Blocks {
    private var people: Set<String> = []
    /// Whose block is on its way to the server, or being taken back there.
    private var changing: Set<String> = []

    public init() {}

    public func contains(_ userId: String) -> Bool { people.contains(userId) }

    public func isChanging(_ userId: String) -> Bool { changing.contains(userId) }

    /// Everyone who is blocked, by ID.
    var all: Set<String> { people }

    /// Follows the session's blocks until it ends or the task is cancelled. A new call starts again
    /// from the current ones.
    public func follow(_ session: FfiSession) async throws {
        let subscription = session.observeBlocks()
        var list = subscription.snapshot().items
        people = Set(list.map(\.id))
        try await PapoModel.follow(subscription) { update in
            try list.apply(update.diffs.map(\.listEdit))
            self.people = Set(list.map(\.id))
        }
    }

    /// Blocks this person, or takes the block back. Gives false, and asks nobody, when it is so
    /// already or while an earlier change is on its way. Throws when the server did not take it, or
    /// did not answer.
    func set(_ isBlocked: Bool, _ userId: String, by session: FfiSession) async throws -> Bool {
        guard contains(userId) != isBlocked, changing.insert(userId).inserted else { return false }
        defer { changing.remove(userId) }
        let operations = session.operations()
        if isBlocked {
            _ = try await operations.blockUser(userId: userId)
            people.insert(userId)
        } else {
            _ = try await operations.unblockUser(userId: userId)
            people.remove(userId)
        }
        return true
    }
}
