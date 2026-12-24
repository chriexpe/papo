import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct SignInTests {
    private let password = "Secret-Enough-1"

    /// Signing in on the proof's server, which has one account already: as a new one, or `again` as
    /// that one.
    private func withSignIn(
        again: Bool = false,
        body: @MainActor (FfiClient, Accounts, SignIn) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let client = try proof.client()
            let accounts = Accounts(client: client)
            let listing = Task { try await accounts.follow() }
            try await eventually { accounts.sessions[session.account()] != nil }
            let server = try #require(
                accounts.servers.first { $0.id == session.account().serverId })
            let signIn = try SignIn(
                client: client, server: server, account: again ? session.account() : nil)
            let following = Task { try await signIn.follow() }
            try await body(client, accounts, signIn)
            following.cancel()
            listing.cancel()
            try await following.value
            try await listing.value
        }
    }

    /// Leaves the proof's account saved with nothing holding its profile, so it can open again.
    private func signInAndShutDown(_ proof: FfiProductionProof) async throws -> FfiAccountId {
        let account = try await proof.login(server: .primary).account()
        try await proof.client().shutDown()
        return account
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewAccountIsSignedInAndBecomesTheOneItsServerShows() async throws {
        try await withSignIn { _, accounts, signIn in
            try await eventually { signIn.identity != nil && signIn.step == .credentials }
            let before = Set(accounts.accounts.map(\.id))
            await signIn.register(username: "newcomer", password: password)
            #expect(signIn.problem == nil)
            try await eventually { signIn.step == .done && accounts.accounts.count > before.count }

            let added = try #require(accounts.accounts.first { !before.contains($0.id) })
            try await eventually {
                let shown = try shownAccount(
                    accounts: accounts.accounts, serverId: signIn.server.id)
                return shown?.id == added.id && accounts.sessions[added.id] != nil
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aWrongPasswordSaysSoAndLeavesTheFormReady() async throws {
        try await withSignIn { _, _, signIn in
            await signIn.signIn(username: "nobody", password: "wrong")
            #expect(signIn.problem == .wrongCredentials)
            #expect(signIn.step == .credentials && !signIn.isBusy)
            #expect(signIn.notice == nil, "nobody was signed in before")
            signIn.forgetProblem()
            #expect(signIn.problem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func signingInAgainAsSomeoneElseIsRefused() async throws {
        try await withSignIn(again: true) { _, accounts, signIn in
            let saved = accounts.accounts.map(\.id)
            await signIn.register(username: "somebodyelse", password: password)
            #expect(signIn.problem == .wrongCredentials)
            #expect(signIn.hasRegistered)
            #expect(accounts.accounts.map(\.id) == saved)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameThatIsTakenIsNoAccountCreatedHere() async throws {
        // The account's own handle refuses the login, so the account that is created stays out.
        try await withSignIn(again: true) { _, _, signIn in
            await signIn.register(username: "somebodyelse", password: password)
            #expect(signIn.hasRegistered)
            await signIn.register(username: "somebodyelse", password: password)
            #expect(signIn.problem == .usernameTaken)
            #expect(!signIn.hasRegistered)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountThatLostItsCredentialsSignsInAgainAsItselfOnly() async throws {
        let secrets = MemorySecretStore()
        try await withProof(secrets: secrets) { proof in
            let account = try await signInAndShutDown(proof)
            await secrets.loseEverything()
            let client = try await proof.reopened()
            let accounts = Accounts(client: client)
            let listing = Task { try await accounts.follow() }
            try await eventually { accounts.isLoaded }
            let server = try #require(accounts.servers.first { $0.id == account.serverId })
            let signIn = try SignIn(client: client, server: server, account: account)
            let following = Task { try await signIn.follow() }
            try await eventually { signIn.step == .credentials }
            #expect(signIn.notice == .sessionExpired)

            await signIn.register(username: "somebodyelse", password: password)
            #expect(signIn.problem == .wrongCredentials)
            #expect(signIn.step == .credentials)
            #expect(accounts.accounts.map(\.id) == [account])

            // The account the proof server is seeded with.
            await signIn.signIn(username: "boundary-proof", password: "Aabcdefghijklmnop!")
            #expect(signIn.problem == nil)
            try await eventually { signIn.step == .done && accounts.sessions[account] != nil }

            following.cancel()
            listing.cancel()
            try await following.value
            try await listing.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerLeavesOnlyWhileNobodyIsSavedOnIt() async throws {
        try await withSignIn { client, accounts, signIn in
            await signIn.removeServer()
            #expect(signIn.problem == nil)
            #expect(accounts.servers.contains(signIn.server), "someone is signed in there")

            let empty = try #require(
                accounts.servers.first { server in
                    !accounts.accounts.contains { $0.id.serverId == server.id }
                })
            try await SignIn(client: client, server: empty, account: nil).removeServer()
            try await eventually { !accounts.servers.contains(empty) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyALoneUnusedServerCanBeChangedForAnother() async throws {
        try await withProof { proof in
            let client = try proof.client()
            let accounts = Accounts(client: client)
            let listing = Task { try await accounts.follow() }
            try await eventually { accounts.servers.count == 2 }
            let other = try #require(accounts.servers.last)
            let first = try #require(accounts.servers.first)
            let signIn = try SignIn(client: client, server: first, account: nil)
            #expect(!signIn.canChangeServer(accounts), "there is another one")

            try await SignIn(client: client, server: other, account: nil).removeServer()
            try await eventually { accounts.servers == [first] }
            #expect(signIn.canChangeServer(accounts))

            await signIn.register(username: "newcomer", password: password)
            try await eventually { !accounts.accounts.isEmpty }
            #expect(!signIn.canChangeServer(accounts), "someone is saved on it")
            listing.cancel()
            try await listing.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aTypedAddressIsCheckedBeforeAnythingIsSaved() async throws {
        try await withSignIn { client, accounts, signIn in
            let saved = accounts.servers
            let known = try await client.addServer(
                typed: " \(signIn.server.address)/ ", saved: saved)
            #expect(known == signIn.server.id)
            await #expect(throws: AddServerProblem.invalidAddress) {
                try await client.addServer(typed: "not an address", saved: saved)
            }
            await #expect(throws: AddServerProblem.unreachable) {
                try await client.addServer(typed: "http://127.0.0.1:9", saved: saved)
            }
            #expect(accounts.servers.map(\.id) == saved.map(\.id))
        }
    }
}
