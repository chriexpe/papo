//! What somebody who may manage roles changes about them and about who has them, and what they see of it
//! when the server refuses, answers late, or somebody else was faster.

import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct ServerRolesTests {
    private static let bakers = "64000000-0000-4000-8000-000000000000"
    private static let member = "40000000-0000-4000-8000-000000000001"

    /// Two roles without permissions, of which the first is `bakers`, and an account that may manage
    /// roles because it owns the server.
    private func withRoles(
        body: @MainActor (FfiProductionProof, OpenAccount) async throws -> Void
    ) async throws {
        try await withProof(members: 3) { proof in
            try await proof.setRoles(server: .primary, names: ["Bakers", "Night kitchen"])
            try await proof.makeAccountOwner(server: .primary)
            try await withOpenAccount(of: proof) { account in
                try await eventually {
                    account.roles.all.map(\.name) == ["Bakers", "Night kitchen"]
                }
                try await body(proof, account)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewRoleGivesNothingAndHasNoColour() async throws {
        try await withRoles { proof, account in
            let hold = try await proof.holdRoleStep(server: .primary, step: .create)
            let making = Task { try await account.roles.carryOut(.create(name: "Millers")) }
            try await hold.started()
            #expect(account.roles.isChanging(.newRole))
            hold.release()
            try await making.value
            try await eventually { account.roles.all.count == 3 }
            let role = account.roles.all[2]
            #expect(role.name == "Millers")
            #expect(role.grants == [])
            #expect(role.label.rgb == nil)
            #expect(!account.roles.isChanging(.newRole))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSwitchStandsWhereItWasPutWhileTheServerDecides() async throws {
        try await withRoles { proof, account in
            let hold = try await proof.holdRoleStep(
                server: .primary, step: .change(roleId: Self.bakers))
            let change = RoleChange.permission(role: Self.bakers, .pinMessage, isGiven: true)
            let changing = Task { try await account.roles.carryOut(change) }
            try await hold.started()
            #expect(account.roles.isChanging(change.part))
            #expect(account.roles[Self.bakers]?.grants == [.pinMessage])
            hold.release()
            try await changing.value
            #expect(!account.roles.isChanging(change.part))
            #expect(account.roles[Self.bakers]?.grants == [.pinMessage])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatTheServerRefusesGoesBack() async throws {
        try await withRoles { proof, account in
            try await proof.failNextRoleStep(
                server: .primary, step: .change(roleId: Self.bakers), status: 503)
            let change = RoleChange.permission(role: Self.bakers, .manageServer, isGiven: true)
            await #expect(throws: FfiOperationError.self) {
                try await account.roles.carryOut(change)
            }
            #expect(!account.roles.isChanging(change.part))
            #expect(account.roles[Self.bakers]?.grants == [])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func changesOfOneRoleAtOnceAllLand() async throws {
        try await withRoles { _, account in
            let colour = FfiRgb(red: 0x46, green: 0xA7, blue: 0x58)
            let changes: [RoleChange] = [
                .permission(role: Self.bakers, .manageChannels, isGiven: true),
                .permission(role: Self.bakers, .sendAttachment, isGiven: true),
                .colour(role: Self.bakers, colour),
                .name(role: Self.bakers, "Master bakers"),
            ]
            let running = changes.map { change in
                Task { try await account.roles.carryOut(change) }
            }
            for change in running { try await change.value }
            try await eventually {
                let role = account.roles[Self.bakers]
                return role?.grants == [.manageChannels, .sendAttachment]
                    && role?.label.color == "#46A758" && role?.name == "Master bakers"
            }
            try await account.roles.carryOut(.colour(role: Self.bakers, nil))
            try await eventually { account.roles[Self.bakers]?.label.color == nil }
            #expect(account.roles[Self.bakers]?.grants == [.manageChannels, .sendAttachment])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameThatAnotherRoleHasIsRefusedForThat() async throws {
        try await withRoles { _, account in
            do {
                try await account.roles.carryOut(.name(role: Self.bakers, "Night kitchen"))
                Issue.record("the server took a name twice")
            } catch let reason as FfiOperationError {
                #expect(reason.isRoleNameTaken)
            }
            #expect(account.roles[Self.bakers]?.name == "Bakers")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRoleIsGivenAndTakenAndCountsNobodyWhoIsBanned() async throws {
        try await withRoles { _, account in
            @MainActor func count() -> Int { account.people.roleHolderCounts()[Self.bakers] ?? 0 }
            try await account.roles.carryOut(.give(role: Self.bakers, to: Self.member))
            try await eventually { count() == 1 }
            try await account.bans.carryOut(BanChange(person: Self.member, isBanned: true))
            try await eventually { count() == 0 }
            try await account.bans.carryOut(BanChange(person: Self.member, isBanned: false))
            try await eventually { count() == 1 }
            try await account.roles.carryOut(.take(role: Self.bakers, from: Self.member))
            try await eventually { count() == 0 }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRoleGoesWhoeverDeletesIt() async throws {
        try await withRoles { proof, account in
            try await proof.deleteRole(server: .primary, roleId: Self.bakers)
            try await eventually { account.roles.isGone(Self.bakers) }
            // Somebody who asked for the same a moment later is not told that it failed.
            try await account.roles.carryOut(.delete(role: Self.bakers))
            let other = try #require(account.roles.all.first).label.id
            try await account.roles.carryOut(.delete(role: other))
            try await eventually { account.roles.all.isEmpty }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoTakesTheirOwnRightAwayLosesThePages() async throws {
        try await withProof(members: 2) { proof in
            let helpers = try await proof.giveAccountRights(
                server: .primary, permissions: [.manageRoles, .manageServer])
            try await withOpenAccount(of: proof) { account in
                try await eventually { account.rights.pages.contains(.roles) }
                try await account.roles.carryOut(
                    .permission(role: helpers, .manageRoles, isGiven: false))
                try await eventually { !account.rights.pages.contains(.roles) }
                #expect(account.rights.pages.contains(.people))
                #expect(account.rights.forbids(.roles) && !account.rights.forbids(.people))
                #expect(account.roles[helpers]?.grants == [.manageServer])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoTakesThemselvesOutOfTheirRoleLosesThePages() async throws {
        try await withProof(members: 2) { proof in
            let helpers = try await proof.giveAccountRights(
                server: .primary, permissions: [.manageRoles])
            try await withOpenAccount(of: proof) { account in
                try await eventually { account.rights.pages.contains(.roles) }
                try await account.roles.carryOut(.take(role: helpers, from: account.id.userId))
                try await eventually { account.rights.pages.isEmpty }
                #expect(account.roles[helpers] != nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoIsRefusedARoleDoesNotHaveIt() async throws {
        try await withRoles { proof, account in
            try await proof.failNextRoleStep(
                server: .primary, step: .give(userId: Self.member), status: 503)
            let change = RoleChange.give(role: Self.bakers, to: Self.member)
            await #expect(throws: FfiOperationError.self) {
                try await account.roles.carryOut(change)
            }
            #expect(!account.roles.isChanging(change.part))
            #expect(account.people.roleHolderCounts()[Self.bakers] == nil)
        }
    }
}

extension FfiServerRole {
    fileprivate var name: String? { label.name }
}
