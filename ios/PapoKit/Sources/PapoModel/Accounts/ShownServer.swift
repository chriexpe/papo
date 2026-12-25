//! Which saved server the app shows, and as which of its accounts. The choice is kept on this
//! device; the servers and accounts are those of `Accounts`.

public import Observation
public import PapoFFI

/// The server that Chats shows. Falls back to the first saved one while there is no choice, or
/// when the chosen server is gone.
@MainActor
@Observable
public final class ShownServer {
    private var chosen: String?

    /// Whether the server of last time was asked for. Until then another one may show.
    public private(set) var isRestored = false

    @ObservationIgnored private let client: FfiClient
    private let accounts: Accounts
    /// The write in progress. The SDK keeps the last one it acknowledged, so they go in turn.
    @ObservationIgnored private var saving: Task<Void, Never>?

    public init(client: FfiClient, accounts: Accounts) {
        self.client = client
        self.accounts = accounts
    }

    /// Whether the saved servers were read.
    var isLoaded: Bool { accounts.isLoaded }

    /// Nil only when no server is saved.
    public var server: FfiSavedServer? {
        accounts.servers.first { $0.id == chosen } ?? accounts.servers.first
    }

    /// The account the server shows; nil when none is saved there.
    public var account: FfiSavedAccount? {
        server.flatMap { accounts.activeAccount(of: $0.id) }
    }

    /// That account's session. Nil while it restores and when it has to sign in.
    public var session: FfiSession? {
        account.flatMap { accounts.sessions[$0.id] }
    }

    /// Goes back to the server of last time, unless one was chosen meanwhile.
    public func restore() async {
        let remembered = try? await client.rememberedPlace().place
        defer { isRestored = true }
        guard chosen == nil, case .server(let id) = remembered else { return }
        chosen = id
    }

    public func show(_ serverId: String) {
        guard chosen != serverId else { return }
        chosen = serverId
        let earlier = saving
        saving = Task { [client] in
            await earlier?.value
            // Not remembered then. It is only where the app opens next time.
            try? await client.rememberPlace(place: .server(serverId: serverId))
        }
    }

    /// Keeps showing the same server when the servers change places: without a choice it is the first.
    public func stay() {
        if let server { show(server.id) }
    }

    /// Waits until the last choice is kept.
    func saved() async {
        await saving?.value
    }
}

extension Accounts {
    /// The account that a server shows: the chosen one, else the first saved for it. None is
    /// chosen after the chosen one was removed.
    public func activeAccount(of serverId: String) -> FfiSavedAccount? {
        // Refuses only what is no server's ID.
        try? shownAccount(accounts: accounts, serverId: serverId)
    }
}
