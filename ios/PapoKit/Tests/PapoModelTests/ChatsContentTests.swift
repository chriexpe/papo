import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ChatsContentTests {
    /// Everything that Chats looks at, followed as the app does.
    @MainActor
    private struct Chats {
        let client: FfiClient
        let accounts: Accounts
        let shown: ShownServer
        let open = OpenAccounts()

        init(_ client: FfiClient) {
            self.client = client
            accounts = Accounts(client: client)
            shown = ShownServer(client: client, accounts: accounts)
        }

        func content(_ standing: AccountStanding? = nil) -> ChatsContent {
            shown.content(open: open, standing: standing)
        }
    }

    private func withChats(
        _ client: FfiClient, body: @MainActor (Chats) async throws -> Void
    ) async throws {
        let chats = Chats(client)
        let listing = Task { try await chats.accounts.follow() }
        let opening = Task { await chats.open.follow(chats.accounts) }
        #expect(chats.content().isLoading)
        await chats.shown.restore()
        try await eventually { !chats.content().isLoading }
        try await body(chats)
        opening.cancel()
        await opening.value
        listing.cancel()
        try await listing.value
    }

    /// Leaves the proof's account saved with nothing holding its profile, so it can open again.
    private func signInAndShutDown(_ proof: FfiProductionProof) async throws -> FfiAccountId {
        let account = try await proof.login(server: .primary).account()
        try await proof.client().shutDown()
        return account
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerNobodyIsSignedInToAsksForItAndThenShowsItsChannels() async throws {
        try await withProof { proof in
            try await withChats(try proof.client()) { chats in
                guard case .signIn(let server, nil) = chats.content() else {
                    Issue.record("expected the sign-in")
                    return
                }
                let session = try await proof.login(server: .primary)
                #expect(session.account().serverId == server.id)
                try await eventually { chats.content().openAccount == session.account() }

                for server in chats.accounts.servers {
                    try await chats.client.removeSaved(serverId: server.id)
                }
                try await eventually { chats.content().hasNoServer }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountItsServerHasNotConfirmedYetIsNotAskedToSignIn() async throws {
        try await withProof { proof in
            let account = try await signInAndShutDown(proof)
            let hold = try await proof.holdVerification(server: .primary)
            try await withChats(try await proof.reopened()) { chats in
                let standing = AccountStanding(client: chats.client, account: account)
                let following = Task { try await standing.follow() }
                #expect(!standing.needsSignIn)
                #expect(chats.content(standing).connectingAccount == account)

                hold.release()
                try await eventually { chats.content(standing).openAccount == account }
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountWithoutItsCredentialsHasToSignInUntilItDid() async throws {
        let secrets = MemorySecretStore()
        try await withProof(secrets: secrets) { proof in
            let account = try await signInAndShutDown(proof)
            await secrets.loseEverything()
            try await withChats(try await proof.reopened()) { chats in
                let standing = AccountStanding(client: chats.client, account: account)
                let following = Task { try await standing.follow() }
                try await eventually { chats.content(standing).signingIn == account }

                let auth = try chats.client.accountAuth(account: account)
                _ = try? await auth.login(
                    username: "boundary-proof", password: "wrong", createdAtUs: 1)
                #expect(chats.content(standing).signingIn == account)

                _ = try await proof.login(server: .primary)
                try await eventually { chats.accounts.sessions[account] != nil }
                let later = AccountStanding(client: chats.client, account: account)
                #expect(!later.needsSignIn)
                try await eventually { chats.content(later).openAccount == account }
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoHasToSignInIsStillAskedAfterATryWithoutAnAnswer() async throws {
        let secrets = MemorySecretStore()
        try await withProof(secrets: secrets) { proof in
            let account = try await signInAndShutDown(proof)
            await secrets.loseEverything()
            try await withChats(try await proof.reopened()) { chats in
                let standing = AccountStanding(client: chats.client, account: account)
                let following = Task { try await standing.follow() }
                try await eventually { chats.content(standing).signingIn == account }

                let auth = try chats.client.accountAuth(account: account)
                try await proof.failInitialSetup(server: .primary, step: .registerOwner)
                _ = try? await auth.register(username: "newcomer", password: "Secret-Enough-1")
                #expect(auth.state() == .needsServer)
                #expect(chats.content(standing).signingIn == account)
                following.cancel()
                try await following.value

                // Followed again, as after a visit to another place, it still knows. A new one
                // cannot.
                let again = Task { try await standing.follow() }
                try await Task.sleep(for: .milliseconds(50))
                #expect(chats.content(standing).signingIn == account)
                let another = AccountStanding(client: chats.client, account: account)
                #expect(chats.content(another).connectingAccount == account)
                again.cancel()
                try await again.value
            }
        }
    }
}

extension ChatsContent {
    fileprivate var isLoading: Bool { if case .loading = self { true } else { false } }
    fileprivate var hasNoServer: Bool { if case .noServer = self { true } else { false } }
    fileprivate var openAccount: FfiAccountId? {
        if case .channels(_, let account) = self { account.id } else { nil }
    }
    fileprivate var connectingAccount: FfiAccountId? {
        if case .connecting(_, let account) = self { account } else { nil }
    }
    fileprivate var signingIn: FfiAccountId? {
        if case .signIn(_, let account) = self { account } else { nil }
    }
}
