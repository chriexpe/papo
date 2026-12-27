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
            let session = try await proof.login(server: .primary)
            try await session.online()
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            try await body(session, account)
            following.cancel()
            await following.value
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
    func aServerIsClosedWithAPasswordAndOpenedAgain() async throws {
        try await withAccount(asOwner: true) { _, account in
            try await eventually { account.facts.server != nil }
            try await account.management.carryOut(.closed(password: "with-a-password"))
            try await eventually { account.facts.server?.public == false }
            try await account.management.carryOut(.open)
            try await eventually { account.facts.server?.public == true }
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
