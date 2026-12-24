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

    /// Opens the saved profile again. The last call's end still holds it for a moment.
    private func reopen(_ proof: FfiProductionProof) async throws -> FfiClient {
        let deadline = ContinuousClock.now + .seconds(10)
        while true {
            do {
                return try await runBlocking { try proof.reopenClient() }
            } catch FfiError.ProfileInUse where ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
        }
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
    func anAccountThatLostItsCredentialsSignsInAgainAsItselfOnly() async throws {
        let secrets = MemorySecretStore()
        try await withProof(secrets: secrets) { proof in
            let account = try await signInAndShutDown(proof)
            await secrets.loseEverything()
            let client = try await reopen(proof)
            let accounts = Accounts(client: client)
            let listing = Task { try await accounts.follow() }
            try await eventually { accounts.isLoaded }
            let server = try #require(accounts.servers.first { $0.id == account.serverId })
            let signIn = try SignIn(client: client, server: server, account: account)
            let following = Task { try await signIn.follow() }
            try await eventually { signIn.step == .credentials }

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
