import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct RecoveryTests {
    private static let password = "Another-Secret-2"

    /// A form that is filled in for the account of `session`, whose server is saved here.
    private func withRecovery(
        body:
            @MainActor (FfiProductionProof, FfiSession, FfiSavedServer, Recovery) async throws
            -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let client = try proof.client()
            let server = try #require(client.observeServers().snapshot().servers.first)
            let recovery = Recovery(client: client, server: server.id)
            recovery.link = try await link(proof)
            recovery.password = Self.password
            try await body(proof, session, server, recovery)
        }
    }

    private func link(_ proof: FfiProductionProof) async throws -> String {
        "papo-reset://passwordchange/" + (try await proof.issueRecoveryToken(server: .primary))
    }

    private func canSignIn(
        _ password: String, _ proof: FfiProductionProof, _ server: FfiSavedServer
    ) async throws -> Bool {
        let auth = try proof.client().auth(serverId: server.id)
        let session = try? await auth.login(
            username: "boundary-proof", password: password, createdAtUs: 0)
        return session != nil
    }

    @Test(.timeLimit(.minutes(1)))
    func aLinkSetsThePasswordAndEndsTheSessions() async throws {
        try await withRecovery { proof, session, server, recovery in
            #expect(recovery.incomplete == nil)
            #expect(await recovery.save(saved: [server]) == server.id)
            #expect(recovery.problem == nil && !recovery.isBusy)
            let counts = try await proof.initialSetupCounts(
                server: .primary, username: "boundary-proof")
            #expect(counts.activeSessions == 0)
            #expect(try await canSignIn(Self.password, proof, server))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aLinkWorksOnce() async throws {
        try await withRecovery { _, _, server, recovery in
            #expect(await recovery.save(saved: [server]) != nil)
            #expect(await recovery.save(saved: [server]) == nil)
            #expect(recovery.problem == .invalidLink)
            recovery.link += " "
            #expect(recovery.problem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aLinkThatNamesAnotherServerIsNotSent() async throws {
        try await withRecovery { proof, _, server, recovery in
            let link = recovery.link
            recovery.link = link + "?server=https://papo.example"
            #expect(await recovery.save(saved: [server]) == nil)
            #expect(recovery.problem == .otherServer)
            recovery.place = .other
            recovery.address = server.address
            #expect(await recovery.save(saved: [server]) == nil)
            #expect(recovery.problem == .otherServer)

            recovery.place = .saved(server.id)
            recovery.link = link + "?server=" + server.address
            #expect(await recovery.save(saved: [server]) == server.id)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatIsNotSavedHereYetIsSaved() async throws {
        try await withProof { proof in
            let client = try proof.client()
            let server = try #require(client.observeServers().snapshot().servers.first)
            _ = try await client.removeServerIfEmpty(serverId: server.id)
            #expect(client.observeServers().snapshot().servers.allSatisfy { $0.id != server.id })

            let recovery = Recovery(client: client, link: try await link(proof))
            recovery.password = Self.password
            recovery.place = .other
            recovery.address = server.address
            try await proof.failNextAccountStep(
                server: .primary, step: .useRecoveryLink, status: 429)
            #expect(await recovery.save(saved: []) == nil)
            // It stays also when the link did not do: the person named it.
            #expect(recovery.problem == .tooManyAttempts && recovery.place == .saved(server.id))
            #expect(client.observeServers().snapshot().servers.contains { $0.id == server.id })
            #expect(await recovery.save(saved: []) == server.id)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatIsWrongWithTheAddressIsSaid() async throws {
        try await withRecovery { _, _, server, recovery in
            recovery.place = .other
            #expect(recovery.incomplete == .address && !recovery.isUnencrypted)
            recovery.address = "ftp://papo.example"
            #expect(await recovery.save(saved: [server]) == nil)
            #expect(recovery.problem == .address(.address(.scheme)))
            recovery.address = "http://papo.example"
            #expect(recovery.isUnencrypted && recovery.problem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aServerThatRefusesSaysWhy() async throws {
        try await withRecovery { proof, _, server, recovery in
            for (status, problem) in [
                (429, .tooManyAttempts), (500, .unclear), (403, .failed),
            ] as [(UInt16, Recovery.Problem)] {
                try await proof.failNextAccountStep(
                    server: .primary, step: .useRecoveryLink, status: status)
                #expect(await recovery.save(saved: [server]) == nil)
                #expect(recovery.problem == problem && !recovery.isBusy)
            }
            #expect(await recovery.save(saved: [server]) == server.id)
        }
    }

    @Test func whatWasNeverSentIsNotCalledUnclear() {
        func problem(_ kind: FfiAuthFailure?, _ reason: FfiError) -> Recovery.Problem {
            Recovery.Problem(FfiAuthError.Failed(classification: kind, reason: reason))
        }
        #expect(problem(.noResponse, .Request(reason: .notDispatched)) == .noAnswer)
        #expect(problem(.noResponse, .Request(reason: .transport)) == .unclear)
        let refusal = FfiError.Request(reason: .problem(status: 400, kind: .invalidParam))
        #expect(problem(nil, refusal) == .passwordRefused)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFormSaysWhichFieldIsNext() async throws {
        try await withProof { proof in
            let recovery = Recovery(client: try proof.client())
            #expect(recovery.incomplete == .link && !recovery.isLinkInvalid)
            #expect(await recovery.save(saved: []) == nil && recovery.problem == nil)
            recovery.link = "anything"
            #expect(recovery.incomplete == .place && recovery.isLinkInvalid)
            #expect(await recovery.save(saved: []) == nil && recovery.problem == .noPlace)
            recovery.place = .other
            #expect(recovery.incomplete == .address)
            recovery.address = "papo.example"
            #expect(recovery.incomplete == .password)
            recovery.password = Self.password
            #expect(recovery.incomplete == nil)
            #expect(await recovery.save(saved: []) == nil)
            #expect(recovery.problem == .invalidLink)
        }
    }
}
