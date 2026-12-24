import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ServerSetupTests {
    private let password = "Secret-Enough-1"
    private let serverPassword = "Shared-Secret-1"

    /// The address of a server that nobody set up yet and that is not saved, and the SDK's own
    /// setup of it.
    private func newServer(
        _ proof: FfiProductionProof
    ) async throws -> (address: String, setup: FfiServerSetup) {
        let client = try proof.client()
        let before = client.observeServers().snapshot().servers
        let setup = try await proof.prepareInitialServer(server: .primary)
        let after = client.observeServers().snapshot().servers.map(\.id)
        return (try #require(before.first { !after.contains($0.id) }).address, setup)
    }

    /// Runs `body` with a `newServer`.
    private func withNewServer(
        body:
            @MainActor (FfiProductionProof, FfiClient, String, FfiServerSetup) async throws -> Void
    ) async throws {
        try await withProof { proof in
            let (address, setup) = try await newServer(proof)
            try await body(proof, proof.client(), address, setup)
        }
    }

    /// Sets the server up as "founder", private with `serverPassword`, and saves it.
    private func savePrivate(
        _ client: FfiClient, _ address: String, _ setup: FfiServerSetup
    ) async throws -> FfiSavedServer {
        _ = try await setup.registerOwner(
            username: "founder", password: SecretBytes(password.utf8))
        _ = try await setup.provision(
            username: "founder", password: SecretBytes(password.utf8),
            request: FfiCreateServerRequest(
                name: "Closed", iconBlob: nil, iconFormat: nil,
                password: SecretBytes(serverPassword.utf8), public: false))
        let serverId = try await client.addServer(typed: address, saved: [])
        return try #require(
            client.observeServers().snapshot().servers.first { $0.id == serverId })
    }

    /// Signs in on a private server and closes the app. Nothing may hold its profile once this
    /// returns.
    private func signInOnPrivateAndClose(
        _ proof: FfiProductionProof
    ) async throws -> (FfiSavedServer, FfiAccountId) {
        let client = try proof.client()
        let (address, setup) = try await newServer(proof)
        let server = try await savePrivate(client, address, setup)
        let signIn = try SignIn(client: client, server: server, account: nil)
        await signIn.unlock(serverPassword: serverPassword)
        await signIn.signIn(username: "founder", password: password)
        let account = try #require(try shown(client, server.id)).id
        try await client.shutDown()
        return (server, account)
    }

    /// The account that `client` shows on a server, if it is signed in.
    private func shown(_ client: FfiClient, _ serverId: String) throws -> FfiSavedAccount? {
        let accounts = client.observeServers().snapshot().accounts
        return try shownAccount(accounts: accounts, serverId: serverId)
    }

    @Test(.timeLimit(.minutes(1)))
    func aTypedAddressLeadsToTheSetupOfANewServerAndBack() async throws {
        try await withNewServer { _, client, address, _ in
            let adding = AddingServer(client: client)
            adding.typed = " \(address)/"
            #expect(await adding.connect(saved: []) == nil)
            #expect(adding.setup?.address == address)
            #expect(adding.line(isEditing: true) == nil)
            adding.changeServer()
            #expect(adding.setup == nil && adding.typed == " \(address)/")
        }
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
            setup.forgetProblem()
            #expect(setup.problem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatIsSetUpBeforeTheOwnerIsSentNeedsNoName() async throws {
        try await withNewServer { _, client, address, theirs in
            let setup = ServerSetup(client: client, typed: address)
            _ = try await theirs.registerOwner(
                username: "theirs", password: SecretBytes(password.utf8))
            _ = try await theirs.provision(
                username: "theirs", password: SecretBytes(password.utf8),
                request: FfiCreateServerRequest(
                    name: "Theirs", iconBlob: nil, iconFormat: nil, password: nil, public: true))
            await setup.use(username: "mine", password: password, isNew: true)
            guard case .done(let serverId) = setup.step else {
                Issue.record("not done: \(String(describing: setup.problem))")
                return
            }
            let saved = client.observeServers().snapshot().servers
            #expect(saved.contains { $0.id == serverId && $0.address == address })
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
            let server = try await savePrivate(client, address, raw)
            let signIn = try SignIn(client: client, server: server, account: nil)
            #expect(signIn.step == .connecting, "it is not known yet that it is private")
            #expect(signIn.serverName == server.shortAddress)
            let following = Task { try await signIn.follow() }
            try await eventually { signIn.step != .connecting }
            #expect(signIn.serverName == "Closed")
            #expect(signIn.step == .serverPassword && signIn.notice == nil)

            await signIn.unlock(serverPassword: "Wrong-Secret-1")
            #expect(signIn.problem == .wrongServerPassword)
            #expect(signIn.step == .serverPassword)
            await signIn.unlock(serverPassword: serverPassword)
            #expect(signIn.problem == nil && signIn.step == .credentials)
            await signIn.signIn(username: "founder", password: password)
            #expect(signIn.problem == nil && signIn.step == .done)

            following.cancel()
            try await following.value
        }
    }

    /// Signing in again on a private server with an account that lost its credentials, once it
    /// asks for the server's password.
    private func withExpiredAccount(body: @MainActor (SignIn) async throws -> Void) async throws {
        let secrets = MemorySecretStore()
        try await withProof(secrets: secrets) { proof in
            let (server, account) = try await signInOnPrivateAndClose(proof)
            await secrets.loseEverything()
            let client = try await proof.reopened()
            let signIn = try SignIn(client: client, server: server, account: account)
            let following = Task { try await signIn.follow() }
            try await eventually { signIn.identity != nil && signIn.step == .serverPassword }
            try await body(signIn)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anExpiredAccountOnAPrivateServerGetsPastItsPassword() async throws {
        try await withExpiredAccount { signIn in
            await signIn.unlock(serverPassword: "Wrong-Secret-1")
            #expect(signIn.problem == .wrongServerPassword)
            #expect(signIn.step == .serverPassword)
            await signIn.unlock(serverPassword: serverPassword)
            #expect(signIn.problem == nil)
            try await eventually { signIn.step == .credentials }
            await signIn.signIn(username: "founder", password: password)
            try await eventually { signIn.step == .done }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedSignInAsksForTheServersPasswordAndGetsPastIt() async throws {
        try await withExpiredAccount { signIn in
            await signIn.signIn(username: "founder", password: password)
            try await eventually { signIn.state == .needsServerPassword }
            #expect(signIn.problem == nil && signIn.step == .serverPassword)
            #expect(signIn.notice == nil, "nothing was open yet that could have closed")
            await signIn.unlock(serverPassword: serverPassword)
            #expect(signIn.state == .needsServerPassword)
            #expect(signIn.step == .credentials && signIn.notice == .sessionExpired)

            // The SDK drops the access it had, as when that lapses.
            await signIn.unlock(serverPassword: "Wrong-Secret-1")
            await signIn.signIn(username: "founder", password: password)
            #expect(signIn.problem == nil)
            try await eventually { signIn.step == .serverPassword }
            #expect(signIn.notice == .accessExpired)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAttemptWithoutAnAnswerIsNotDone() async throws {
        try await withNewServer { proof, client, address, raw in
            let server = try await savePrivate(client, address, raw)
            let signIn = try SignIn(client: client, server: server, account: nil)
            let following = Task { try await signIn.follow() }
            await signIn.unlock(serverPassword: serverPassword)
            try await proof.failInitialSetup(server: .primary, step: .registerOwner)
            await signIn.register(username: "newcomer", password: password)
            #expect(signIn.problem == .noAnswer)
            #expect(!signIn.mayLackLocalNetwork, "this server is on the device itself")
            try await eventually { signIn.state == .needsServer }
            #expect(signIn.step == .credentials)

            await signIn.unlock(serverPassword: serverPassword)
            #expect(signIn.problem == nil && signIn.step == .credentials)
            await signIn.signIn(username: "founder", password: password)
            try await eventually { signIn.step == .done }
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func beingAskedForTheServersPasswordIsNoWrongPassword() async throws {
        try await withNewServer { _, client, address, raw in
            let server = try await savePrivate(client, address, raw)
            let signIn = try SignIn(client: client, server: server, account: nil)
            let following = Task { try await signIn.follow() }
            await signIn.signIn(username: "founder", password: password)
            #expect(signIn.problem == nil)
            try await eventually { signIn.step == .serverPassword }

            following.cancel()
            try await following.value
        }
    }
}
