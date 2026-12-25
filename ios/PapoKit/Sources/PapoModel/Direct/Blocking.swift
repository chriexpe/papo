//! Blocking somebody, and taking it back. The server hides their conversation from both of them and
//! leaves it hidden after an unblock, so it is opened again here.

extension DirectList {
    /// Blocks this person at once, or takes it back. Taking it back also brings their conversation
    /// back, but only one that was listed since the app started: nobody asked for a new one.
    ///
    /// Does nothing when it is so already. Throws `OpeningDirectFailure.failed` when only the
    /// conversation did not come back, and otherwise what kept the server from taking the change or
    /// from answering.
    public func setBlocked(
        _ isBlocked: Bool, _ userId: String, by account: OpenAccount,
        within limit: Duration = .seconds(10)
    ) async throws {
        try await account.blocks.set(isBlocked, userId, by: account.session) {
            guard !isBlocked, hasListed(userId, of: account.id) else { return }
            do {
                _ = try await reopen(with: userId, from: account.session, within: limit)
            } catch OpeningDirectFailure.refused {
                // They block this account too. Taking back its own block is all there is to do.
            }
        }
    }
}
