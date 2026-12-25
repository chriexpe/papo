//! What Direct shows, followed as the app does, for tests about direct conversations.

import PapoFFI
import Testing

@testable import PapoModel

/// Everything that Direct looks at.
@MainActor
struct Direct {
    let accounts: Accounts
    let list = DirectList()
    let open = OpenAccounts()

    var content: DirectContent { list.content(of: accounts, open: open) }
    var ids: [String] { list.conversations.map(\.channelId) }
    var count: String? { list.badge(open: open).count }

    /// The account of `session` with the ID of its server's member 1, once both are known.
    func account(
        of session: FfiSession, line: Int = #line
    ) async throws -> (OpenAccount, member: String) {
        var found: (OpenAccount, String)?
        try await eventually(line: line) {
            guard let account = open[session.account()],
                let member = account.people.members.first(where: { $0.username == "member-00001" })
            else { return false }
            found = (account, member.id)
            return true
        }
        return try #require(found)
    }
}

@MainActor
func withDirect(
    _ proof: FfiProductionProof, body: @MainActor (Direct) async throws -> Void
) async throws {
    let direct = Direct(accounts: Accounts(client: try proof.client()))
    #expect(direct.content == .loading)
    let saved = Task { try await direct.accounts.follow() }
    let opening = Task { await direct.open.follow(direct.accounts) }
    let listing = Task { await direct.list.follow(direct.accounts) }
    try await body(direct)
    listing.cancel()
    await listing.value
    opening.cancel()
    await opening.value
    saved.cancel()
    try await saved.value
}

extension FfiProductionProof {
    /// Changes something about the server that `account` hears of, and waits until it did.
    @MainActor
    func renameFirstChannel(of account: OpenAccount) async throws {
        _ = try await renameChannel(server: .primary, index: 0, name: "renamed")
        try await eventually { account.channels.channels.contains { $0.name == "renamed" } }
    }
}
