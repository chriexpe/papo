//! Taking an account or a server off this device. The SDK hides it first and deletes what is kept
//! for it afterwards, so an error alone does not tell whether it is gone.

public import PapoFFI

/// Why an account or a server did not leave as asked.
public enum LeavingProblem: Error, Equatable {
    /// It is still saved, as before.
    case failed
    /// It left, but something that was kept for it could not be deleted yet. The SDK tries again
    /// when the app starts, and `finishLeaving` tries now.
    case unfinished
}

extension FfiClient {
    /// Ends the account's session and removes the account with all that is kept for it. A server
    /// that does not answer does not hold this up: the sign-in is deleted here either way.
    ///
    /// When the server showed it, the server shows the next of its accounts.
    public func signOut(_ account: FfiAccountId) async throws(LeavingProblem) {
        try? await accountAuth(account: account).logout()
        try? await removeAccount(account: account)
        await makeSignOutsFinal { $0 == .account(account: account) }
        let list = savedList()
        if list.accounts.contains(where: { $0.id == account }) { throw .failed }
        let others = list.accounts.filter { $0.id.serverId == account.serverId }
        if let next = others.first, !others.contains(where: \.active) {
            // Without a choice the first one shows as well, only without its server's badge.
            try? await setActiveAccount(serverId: next.id.serverId, account: next.id)
        }
        try list.checkRemovals { $0 == .account(account: account) }
    }

    /// Removes the server and every account on it from this device. On the server they stay.
    public func removeSaved(serverId: String) async throws(LeavingProblem) {
        try? await removeServer(serverId: serverId)
        let list = savedList()
        if list.servers.contains(where: { $0.id == serverId }) { throw .failed }
        try list.checkRemovals { target in
            switch target {
            case .server(let id): id == serverId
            case .account(let account): account.serverId == serverId
            case .unsupported: false
            }
        }
    }

    /// Deletes what an earlier removal could not, also when the app ended in the middle of it.
    public func finishLeaving() async throws(LeavingProblem) {
        await makeSignOutsFinal { _ in true }
        try? await retryRemovals()
        try savedList().checkRemovals { _ in true }
    }

    /// Turns sign-outs that did not finish into removals. Finished as they are, their accounts
    /// would come back signed out, and until then nobody could sign in as them again. The server is
    /// not asked again to end the session; the sign-in for it is deleted here.
    private func makeSignOutsFinal(_ isMeant: (FfiRemovalTarget) -> Bool) async {
        for job in savedList().removals where job.mode == .signOut && isMeant(job.target) {
            try? await forgetRemovalLocally(jobId: job.id)
        }
    }

    /// What the SDK has now.
    private func savedList() -> FfiServerListSnapshot {
        let subscription = observeServers()
        defer { subscription.cancel() }
        return subscription.snapshot()
    }
}

extension FfiServerListSnapshot {
    fileprivate func checkRemovals(
        _ isMeant: (FfiRemovalTarget) -> Bool
    ) throws(LeavingProblem) {
        if removals.contains(where: { $0.failure != nil && isMeant($0.target) }) {
            throw .unfinished
        }
    }
}
