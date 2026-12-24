//! What Chats shows: the channels, or what stands between the person and them.

public import PapoFFI

public enum ChatsContent {
    /// Not known yet which servers are saved, or which one showed last time.
    case loading
    case noServer
    /// Nobody is signed in there. With an account, that one has to sign in again.
    case signIn(FfiSavedServer, FfiAccountId?)
    /// The account is saved, and its server has not confirmed it since the app started.
    case connecting(FfiSavedServer, FfiAccountId)
    case channels(FfiSavedServer, OpenAccount)
}

extension ShownServer {
    /// `standing` is that of the account that shows; another one's says nothing here.
    public func content(open: OpenAccounts, standing: AccountStanding?) -> ChatsContent {
        guard isRestored, isLoaded else { return .loading }
        guard let server else { return .noServer }
        guard let account = account?.id else { return .signIn(server, nil) }
        if let standing, standing.account == account, standing.needsSignIn {
            return .signIn(server, account)
        }
        return open[account].map { .channels(server, $0) } ?? .connecting(server, account)
    }
}
