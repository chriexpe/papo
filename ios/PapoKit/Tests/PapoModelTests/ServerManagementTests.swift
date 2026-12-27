//! What the owner of a server changes about it, and that nobody else is offered to.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct ServerManagementTests {
    private func withAccount(
        asOwner: Bool, body: @MainActor (FfiSession, OpenAccount) async throws -> Void
    ) async throws {
        try await withProof { proof in
            if asOwner { try await proof.makeAccountOwner(server: .primary) }
            try await withOpenAccount(of: proof) { account in
                try await body(account.session, account)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theOwnerRenamesTheServerAndItsAccessStays() async throws {
        try await withAccount(asOwner: true) { _, account in
            try await eventually { account.rights.pages.contains(.general) }
            #expect(Set(account.rights.pages).isSuperset(of: [.emoji, .webhooks, .auditLog]))
            try await eventually { account.facts.server != nil }
            let access = account.facts.server?.public
            try await account.management.carryOut(.name("The Bakery"))
            try await eventually { account.facts.server?.name == "The Bakery" }
            #expect(account.facts.server?.public == access)
            #expect(!account.management.isChanging(.name))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPasswordForTheServerSignsItsOwnerOut() async throws {
        try await withAccount(asOwner: true) { session, account in
            try await eventually { account.facts.server != nil }
            try await account.management.carryOut(.closed(password: "with-a-password"))
            #expect(account.management.hasEndedSession)
            #expect(session.auth().state() == .expired)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPasswordWhoseAnswerIsLostIsSaved() async throws {
        try await withProof { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await withOpenAccount(of: proof) { account in
                try await eventually { account.facts.server != nil }
                let held = try await proof.holdServerRequest(
                    server: .primary, request: .changeServer)
                // The server ends the connection before it answers, and the answer never comes.
                try await account.management.carryOut(.closed(password: "with-a-password"))
                #expect(account.management.hasEndedSession)
                held.release()
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPasswordThatTheServerRefusesIsNotSaved() async throws {
        try await withProof { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await withOpenAccount(of: proof) { account in
                try await eventually { account.facts.server != nil }
                try await proof.failNextServerRequest(
                    server: .primary, request: .changeServer, status: 503)
                await #expect(throws: FfiOperationError.self) {
                    try await account.management.carryOut(.closed(password: "with-a-password"))
                }
                #expect(!account.management.hasEndedSession)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameWhoseAnswerIsLostTurnsOutToBeSaved() async throws {
        try await withProof { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await withOpenAccount(of: proof) { account in
                try await eventually { account.facts.server != nil }
                let held = try await proof.holdServerRequest(
                    server: .primary, request: .changeServer)
                let change = ServerChange.name("The Bakery")
                #expect(!change.isSettled(for: account))
                let changing = Task { try await account.management.carryOut(change) }
                try await held.waitStarted()
                try await proof.disconnectGateway(server: .primary)
                await #expect(throws: FfiOperationError.self) { try await changing.value }
                held.release()
                try await eventually { change.isSettled(for: account) }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyElseIsOfferedAPage() async throws {
        try await withAccount(asOwner: false) { session, account in
            try await eventually {
                if case .available = session.observeAccountCapabilities().snapshot().server {
                    return true
                }
                return false
            }
            #expect(account.rights.pages.isEmpty)
        }
    }
}
