//! What Direct shows and what its tab counts, from every open account together.

public import PapoFFI

public enum DirectContent: Equatable, Sendable {
    /// The accounts are open, and not all of them have said yet which conversations they have.
    case loading
    /// Another account may have some: it waits for its server or for a sign-in. Also without any.
    case waiting
    /// Nobody has a direct conversation.
    case empty
    /// Newest activity first.
    case conversations([FfiDirectMessageItem])
}

extension DirectList {
    public func content(of accounts: Accounts, open: OpenAccounts) -> DirectContent {
        if !conversations.isEmpty { return .conversations(conversations) }
        guard accounts.isLoaded else { return .loading }
        let known = accounts.accounts.map { open[$0.id]?.badges.isComplete }
        if known.contains(false) { return .loading }
        return known.isEmpty || known.contains(nil) ? .waiting : .empty
    }

    /// How many messages of the listed conversations were not read yet.
    public func badge(open: OpenAccounts) -> UnreadBadge {
        .total(of: conversations.lazy.map(open.badge(of:)))
    }
}

extension OpenAccounts {
    public func badge(of conversation: FfiDirectMessageItem) -> UnreadBadge {
        self[conversation.account]?.badges[conversation.channelId] ?? .none
    }
}
