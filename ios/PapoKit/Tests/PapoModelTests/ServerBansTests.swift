//! Who can be banned from a server, and how somebody is found for that.

import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct ServerBansTests {
    private static let member = "40000000-0000-4000-8000-000000000001"

    private func withOwner(
        body: @MainActor (FfiProductionProof, OpenAccount) async throws -> Void
    ) async throws {
        try await withProof(members: 3) { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await withOpenAccount(of: proof) { account in try await body(proof, account) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBanAndItsEndShowInTheList() async throws {
        try await withOwner { _, account in
            let search = MemberSearch(account)
            let following = Task { await search.follow() }
            @MainActor func banned() -> [String]? {
                search.found?.filter { $0.banned == true }.map(\.id)
            }
            try await eventually { banned() == [] }
            try await account.bans.carryOut(BanChange(person: Self.member, isBanned: true))
            try await eventually { banned() == [Self.member] }
            try await account.bans.carryOut(BanChange(person: Self.member, isBanned: false))
            try await eventually { banned() == [] }
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBanThatTheServerRefusesChangesNothing() async throws {
        try await withOwner { proof, account in
            try await eventually { account.people[Self.member] != nil }
            try await proof.failNextRoleStep(
                server: .primary, step: .ban(userId: Self.member), status: 503)
            await #expect(throws: FfiOperationError.self) {
                try await account.bans.carryOut(BanChange(person: Self.member, isBanned: true))
            }
            #expect(!account.bans.isChanging(Self.member))
            #expect(account.people[Self.member]?.banned == false)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyBansThemselvesOrTheOwner() async throws {
        try await withOwner { _, account in
            #expect(account.banBarrier(of: account.id.userId) == .isSelf)
            try await eventually { account.banBarrier(of: Self.member) == nil }
        }
        // Before the server said whose it is, everybody else could be the owner.
        try await withProofServer(members: 2) { _, session in
            let account = OpenAccount(session)
            #expect(account.banBarrier(of: Self.member) == .unknownOwner)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func somebodyIsFoundByNameUsernameOrTheStartOfTheirId() async throws {
        try await withProof(members: 3) { proof in
            try await proof.setMemberProfile(
                server: .primary, member: 1,
                profile: FfiProofProfile(
                    nickname: "Lia Moreau", description: nil, roles: [], hasBanner: false))
            try await withOpenAccount(of: proof) { account in
                let search = MemberSearch(account)
                let following = Task { await search.follow() }
                for query in ["lia mo", "@member-00001", Self.member] {
                    search.query = query
                    try await eventually { search.found?.map(\.id) == [Self.member] }
                }
                search.query = "@lia"
                try await eventually { search.found?.isEmpty == true }
                following.cancel()
                await following.value
            }
        }
    }
}
