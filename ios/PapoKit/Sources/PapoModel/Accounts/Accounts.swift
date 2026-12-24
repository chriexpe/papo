//! The servers and accounts saved on this device, and each account's current session.
//! Order, restoration and removal are the SDK's; this holds what it published.

public import Observation
public import PapoFFI

/// One client's saved servers, accounts and sessions. A replacement client gets a fresh one.
@MainActor
@Observable
public final class Accounts {
    /// Saved servers, in the order the user gave them.
    public private(set) var servers: [FfiSavedServer] = []

    /// Saved accounts of every server, signed in or not.
    public private(set) var accounts: [FfiSavedAccount] = []

    /// Servers and accounts that are being removed, or whose removal needs the user.
    public private(set) var removals: [FfiRemovalJob] = []

    /// Whether the saved servers were read. Until then an empty list means nothing.
    public private(set) var isLoaded = false

    /// The open session of each account that has one. An account that signs in again gets a new
    /// session; what followed the old one ends with it.
    public private(set) var sessions: [FfiAccountId: FfiSession] = [:]

    private let client: FfiClient

    public init(client: FfiClient) {
        self.client = client
    }

    /// Follows the client until it closes or the task is cancelled. A new call starts again from
    /// what is saved then, and keeps the sessions that are still open.
    public func follow() async throws {
        let saved = client.observeServers()
        let changes = SessionChanges(client.observeSessionChanges())
        show(saved.snapshot())
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.follow(saved) }
            group.addTask { try await self.follow(changes) }
            // Not `waitForAll`: that would keep an error back until the other one ended too.
            for try await _ in group {}
        }
    }

    /// Tells every account that its connection may be dead: after the network changed or the app
    /// came back. The SDK keeps a connection that still answers, and a call on it.
    public func reconnectAll() {
        for account in accounts {
            // An account that is signed out or being removed refuses; there is nothing to do.
            try? client.reconnectAccount(account: account.id)
        }
    }

    private func follow(_ saved: FfiServerListSubscription) async throws {
        try await PapoModel.follow(saved) { update in try self.apply(update) }
    }

    private func follow(_ changes: SessionChanges) async throws {
        try await PapoModel.follow(changes) { self.refreshSessions() }
    }

    private func show(_ snapshot: FfiServerListSnapshot) {
        servers = snapshot.servers
        accounts = snapshot.accounts
        removals = snapshot.removals
        isLoaded = true
        refreshSessions()
    }

    private func apply(_ update: FfiServerListUpdate) throws {
        var newServers = servers
        var newAccounts = accounts
        var newRemovals = removals
        try newServers.apply(update.servers.map(\.listEdit))
        try newAccounts.apply(update.accounts.map(\.listEdit))
        try newRemovals.apply(update.removals.map(\.listEdit))
        servers = newServers
        accounts = newAccounts
        removals = newRemovals
        refreshSessions()
    }

    /// Drops sessions that closed or whose account is gone, and looks for the missing ones.
    private func refreshSessions() {
        var current: [FfiAccountId: FfiSession] = [:]
        for account in accounts.map(\.id) {
            if let open = sessions[account], !open.isClosed() {
                current[account] = open
            } else {
                // None yet while it restores or is signed out: the next change says when to look.
                current[account] = try? client.session(account: account)
            }
        }
        sessions = current
    }
}

/// The client's session changes as a subscription. They carry nothing: each says to look again.
private final class SessionChanges: SdkSubscription {
    private let changes: FfiSessionChanges

    init(_ changes: FfiSessionChanges) {
        self.changes = changes
    }

    func next() async throws -> Void? {
        try await changes.next() ? () : nil
    }

    func cancel() {
        changes.cancel()
    }
}
