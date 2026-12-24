import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct LeavingTests {
    private func withAccounts(
        secrets: any FfiSecretStore = MemorySecretStore(),
        body: @MainActor (FfiProductionProof, FfiSession, Accounts) async throws -> Void
    ) async throws {
        try await withProof(secrets: secrets) { proof in
            let session = try await proof.login(server: .primary)
            try await proof.waitOnline(session: session)
            let accounts = Accounts(client: try proof.client())
            let following = Task { try await accounts.follow() }
            try await eventually { accounts.sessions[session.account()] != nil }
            try await body(proof, session, accounts)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func signingOutLeavesTheOtherAccountShown() async throws {
        try await withAccounts { proof, first, accounts in
            let client = try proof.client()
            let server = first.account().serverId
            let kept = try #require(accounts.sessions[first.account()])
            let auth = try client.auth(serverId: server)
            _ = try await auth.register(username: "newcomer", password: "Secret-Enough-1")
            let second = try await client.signIn(
                through: auth, username: "newcomer", password: "Secret-Enough-1")
            try await eventually { accounts.activeAccount(of: server)?.id == second.account() }

            try await client.signOut(second.account())
            try await eventually { accounts.accounts.map(\.id) == [first.account()] }
            #expect(accounts.activeAccount(of: server)?.id == first.account())
            try await eventually { accounts.activeAccount(of: server)?.active == true }
            #expect(accounts.sessions[first.account()] === kept)

            try await client.signOut(first.account())
            try await eventually { accounts.accounts.isEmpty }
            #expect(accounts.activeAccount(of: server) == nil)
            #expect(accounts.servers.contains { $0.id == server })
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountWithoutItsCredentialsLeavesToo() async throws {
        let secrets = MemorySecretStore()
        try await withAccounts(secrets: secrets) { proof, session, accounts in
            await secrets.loseEverything()
            try await proof.client().signOut(session.account())
            try await eventually { accounts.accounts.isEmpty }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRemovedServerTakesItsAccountsWithIt() async throws {
        try await withAccounts { proof, session, accounts in
            let server = session.account().serverId
            try await proof.client().removeSaved(serverId: server)
            try await eventually {
                accounts.accounts.isEmpty && !accounts.servers.contains { $0.id == server }
            }
            await #expect(throws: Never.self) { try await proof.client().finishLeaving() }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatCouldNotBeDeletedIsToldAndCanBeTriedAgain() async throws {
        let secrets = StubbornSecretStore()
        try await withAccounts(secrets: secrets) { proof, session, accounts in
            let client = try proof.client()
            await secrets.refuseDeleting(true)
            await #expect(throws: LeavingProblem.unfinished) {
                try await client.signOut(session.account())
            }
            try await eventually { accounts.accounts.isEmpty }
            await #expect(throws: LeavingProblem.unfinished) { try await client.finishLeaving() }

            await secrets.refuseDeleting(false)
            try await client.finishLeaving()
            try await eventually { accounts.removals.isEmpty }
            #expect(accounts.accounts.isEmpty, "it does not come back signed out")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNextAccountIsChosenAlsoWhenSomethingCouldNotBeDeleted() async throws {
        let secrets = StubbornSecretStore()
        try await withAccounts(secrets: secrets) { proof, first, accounts in
            let client = try proof.client()
            let server = first.account().serverId
            let auth = try client.auth(serverId: server)
            _ = try await auth.register(username: "newcomer", password: "Secret-Enough-1")
            let second = try await client.signIn(
                through: auth, username: "newcomer", password: "Secret-Enough-1")
            await secrets.refuseDeleting(true)
            await #expect(throws: LeavingProblem.unfinished) {
                try await client.signOut(second.account())
            }
            try await eventually {
                accounts.accounts.map(\.id) == [first.account()] && accounts.accounts[0].active
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSignOutThatTheAppDidNotLiveToFinishIsFinishedLater() async throws {
        try await withProof { proof in
            let account = try await proof.login(server: .primary).account()
            let answer = try await proof.holdInitialSetup(server: .primary, step: .logout)
            let leaving = Task {
                try? await proof.client().signOut(account)
            }
            try await answer.waitStarted()
            try await proof.client().shutDown()
            answer.release()
            await leaving.value

            let client = try await proof.reopened()
            try await client.finishLeaving()
            let left = client.observeServers().snapshot()
            #expect(left.accounts.isEmpty && left.removals.isEmpty)
            let auth = try client.auth(serverId: account.serverId)
            // The account the proof server is seeded with.
            let again = try await client.signIn(
                through: auth, username: "boundary-proof", password: "Aabcdefghijklmnop!")
            #expect(again.account() == account)
        }
    }
}

/// A keychain that can refuse to delete, as while the phone is locked.
private actor StubbornSecretStore: FfiSecretStore {
    private let kept = MemorySecretStore()
    private var refuses = false

    func refuseDeleting(_ refuses: Bool) { self.refuses = refuses }

    func read(key: FfiSecretKey) async throws -> FfiSecretRead { try await kept.read(key: key) }

    func write(key: FfiSecretKey, value: SecretBytes) async throws {
        try await kept.write(key: key, value: value)
    }

    func delete(key: FfiSecretKey) async throws {
        if refuses { throw FfiSecretStoreError.AccessDenied }
        try await kept.delete(key: key)
    }
}
