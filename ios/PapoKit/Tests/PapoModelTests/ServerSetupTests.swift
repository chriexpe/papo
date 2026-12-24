import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ServerSetupTests {
    private let password = "Secret-Enough-1"

    /// A server that nobody set up yet, and not saved. `body` gets its address and the SDK's own
    /// setup of it.
    private func withNewServer(
        body:
            @MainActor (FfiProductionProof, FfiClient, String, FfiServerSetup) async throws -> Void
    ) async throws {
        try await withProof { proof in
            let client = try proof.client()
            let before = client.observeServers().snapshot().servers
            let setup = try await proof.prepareInitialServer(server: .primary)
            let after = client.observeServers().snapshot().servers.map(\.id)
            let address = try #require(before.first { !after.contains($0.id) }).address
            try await body(proof, client, address, setup)
        }
    }

    /// The account that `client` shows on a server, if it is signed in.
    private func shown(_ client: FfiClient, _ serverId: String) throws -> FfiSavedAccount? {
        let accounts = client.observeServers().snapshot().accounts
        return try shownAccount(accounts: accounts, serverId: serverId)
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewServerIsNamedSavedAndItsOwnerSignedIn() async throws {
        try await withNewServer { proof, client, address, _ in
            await #expect(throws: AddServerProblem.notSetUp) {
                try await client.addServer(typed: address, saved: [])
            }
            let setup = ServerSetup(client: client, typed: address)
            await setup.use(username: "founder", password: password, isNew: true)
            #expect(setup.step == .name && setup.problem == nil)
            await setup.create(name: "Fresh")

            guard case .done(let serverId) = setup.step else {
                Issue.record("not done: \(String(describing: setup.problem))")
                return
            }
            #expect(try shown(client, serverId)?.username == "founder")
            let found = try await proof.discoverProvisionedServer(server: .primary)
            #expect(found.name == "Fresh")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnclearAnswerIsCheckedBeforeTheNextTry() async throws {
        try await withNewServer { proof, client, address, _ in
            let setup = ServerSetup(client: client, typed: address)
            await setup.use(username: "founder", password: password, isNew: true)
            try await proof.failInitialSetup(server: .primary, step: .createServer)
            await setup.create(name: "Fresh")
            #expect(setup.step == .name && setup.problem == .failed, "nothing was created")

            await setup.create(name: "Fresh")
            guard case .done = setup.step else {
                Issue.record("not done: \(String(describing: setup.problem))")
                return
            }
            let counts = try await proof.initialSetupCounts(server: .primary, username: "founder")
            #expect(counts.created == 1 && counts.creations == 2)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aWrongOwnerPasswordGoesBackToThatStep() async throws {
        try await withNewServer { _, client, address, _ in
            let setup = ServerSetup(client: client, typed: address)
            await setup.use(username: "nobody", password: "wrong", isNew: false)
            await setup.create(name: "Fresh")
            #expect(setup.step == .owner)
            #expect(setup.problem == .owner(.wrongCredentials))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatSomeoneElseSetUpMeanwhileIsJustSaved() async throws {
        try await withNewServer { _, client, address, theirs in
            let setup = ServerSetup(client: client, typed: address)
            await setup.use(username: "mine", password: password, isNew: true)
            _ = try await theirs.registerOwner(
                username: "theirs", password: SecretBytes(password.utf8))
            _ = try await theirs.provision(
                username: "theirs", password: SecretBytes(password.utf8),
                request: FfiCreateServerRequest(
                    name: "Theirs", iconBlob: nil, iconFormat: nil, password: nil, public: true))
            await setup.create(name: "Mine")
            guard case .done(let serverId) = setup.step else {
                Issue.record("not done: \(String(describing: setup.problem))")
                return
            }
            #expect(try shown(client, serverId)?.username == "mine")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPrivateServerAsksForItsPasswordFirst() async throws {
        try await withNewServer { _, client, address, raw in
            _ = try await raw.registerOwner(
                username: "founder", password: SecretBytes(password.utf8))
            _ = try await raw.provision(
                username: "founder", password: SecretBytes(password.utf8),
                request: FfiCreateServerRequest(
                    name: "Closed", iconBlob: nil, iconFormat: nil,
                    password: SecretBytes("Shared-Secret-1".utf8), public: false))
            let serverId = try await client.addServer(typed: address, saved: [])
            let server = try #require(
                client.observeServers().snapshot().servers.first { $0.id == serverId })
            let signIn = try SignIn(client: client, server: server, account: nil)
            let following = Task { try await signIn.follow() }
            try await eventually { signIn.step == .serverPassword }

            await signIn.unlock(serverPassword: "Wrong-Secret-1")
            #expect(signIn.problem == .wrongServerPassword)
            #expect(signIn.step == .serverPassword)
            await signIn.unlock(serverPassword: "Shared-Secret-1")
            #expect(signIn.problem == nil && signIn.step == .credentials)
            await signIn.signIn(username: "founder", password: password)
            #expect(signIn.problem == nil && signIn.step == .done)

            following.cancel()
            try await following.value
        }
    }
}
