//! Whom one account blocks. The server keeps the list, and tells it only to the one who blocks:
//! whether somebody else blocks this account shows when the server refuses something.

public import Observation
public import PapoFFI

/// The blocks of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class Blocks {
    private var people: Set<String> = []
    /// What the server says of them, in its order.
    private var listed: [FfiMemberItem] = []
    /// The people whose block is being changed, with whether they will be blocked then.
    private var changing: [String: Bool] = [:]

    public init() {}

    /// Everyone who is blocked, in the server's order. Also those who have left the server, whom nothing
    /// else names any more. Somebody whose block is new is here a moment later.
    public var members: [FfiMemberItem] { listed.filter { people.contains($0.id) } }

    public func contains(_ userId: String) -> Bool { people.contains(userId) }

    public func isChanging(_ userId: String) -> Bool { changing[userId] != nil }

    /// Whether this person's block is being taken back.
    func isEnding(_ userId: String) -> Bool { changing[userId] == false }

    /// Everyone who is blocked, by ID.
    var all: Set<String> { people }

    /// Follows the session's blocks until it ends or the task is cancelled. A new call starts again
    /// from the current ones.
    public func follow(_ session: FfiSession) async throws {
        let subscription = session.observeBlocks()
        listed = subscription.snapshot().items
        people = Set(listed.map(\.id))
        try await PapoModel.follow(subscription) { update in
            try self.listed.apply(update.diffs.map(\.listEdit))
            self.people = Set(self.listed.map(\.id))
        }
    }

    /// Blocks this person, or takes the block back. What the server took is followed by
    /// `afterwards`, with which the change ends. Does nothing when it is so already or while an
    /// earlier change is on its way. Throws when the server did not take it, or did not answer, and
    /// what `afterwards` throws.
    func set(
        _ isBlocked: Bool, _ userId: String, by session: FfiSession,
        afterwards: () async throws -> Void
    ) async throws {
        guard contains(userId) != isBlocked, !isChanging(userId) else { return }
        changing[userId] = isBlocked
        defer { changing[userId] = nil }
        let operations = session.operations()
        if isBlocked {
            let result = try await operations.blockUser(userId: userId)
            people.insert(userId)
            await session.readAgain(.social, after: result.refresh)
        } else {
            let result = try await operations.unblockUser(userId: userId)
            people.remove(userId)
            await session.readAgain(.social, after: result.refresh)
        }
        try await afterwards()
    }
}
