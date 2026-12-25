//! Blocking somebody, and taking it back. The server hides their conversation from both of them and
//! leaves it hidden after an unblock, so it is opened again here.

extension DirectList {
    /// Blocks this person at once, or takes it back. Taking it back also brings their conversation
    /// back, but only one that was listed since the app started: nobody asked for a new one.
    ///
    /// Does nothing when it is so already. Throws when the server did not take it, or did not answer.
    public func setBlocked(
        _ isBlocked: Bool, _ userId: String, by account: OpenAccount
    ) async throws {
        try await account.blocks.set(isBlocked, userId, by: account.session) {
            guard !isBlocked, hasListed(userId, of: account.id) else { return }
            // Not possible while they block this account too. The unblock counts all the same.
            _ = try? await open(with: userId, from: account.session)
        }
    }
}
