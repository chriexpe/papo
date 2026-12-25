import Foundation
import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct PersonProfileTests {
    /// Opens the profile of a seeded member and keeps it open while `body` runs.
    private func withProfile(
        of userId: String, _ session: FfiSession,
        body: @MainActor (PersonProfile) async throws -> Void
    ) async throws {
        let profile = PersonProfile(session: session, userId: userId)
        #expect(profile.facts == nil && !profile.hasFailed)
        let staying = Task { await profile.stay() }
        try await body(profile)
        staying.cancel()
        await staying.value
    }

    /// The ID of a seeded member, which is known once the people are.
    private func id(of member: String, _ session: FfiSession) async throws -> String {
        var id: String?
        try await eventually {
            id = session.observeMembers().snapshot().items.first { $0.username == member }?.id
            return id != nil
        }
        return id!
    }

    @Test(.timeLimit(.minutes(1)))
    func aProfileSaysWhatThePersonWrote() async throws {
        try await withProof { proof in
            try await proof.setRoles(server: .primary, names: ["Kitchen", "Night"])
            try await proof.setMemberProfile(
                server: .primary, member: 1,
                profile: FfiProofProfile(
                    nickname: "Lia", description: " Bakes. ", roles: [1, 0], hasBanner: true))
            let session = try await proof.login(server: .primary)
            let lia = try await id(of: "member-00001", session)
            try await withProfile(of: lia, session) { profile in
                try await eventually { profile.facts != nil }
                let facts = try #require(profile.facts)
                #expect(facts.member.nickname == "Lia" && facts.about == "Bakes.")
                #expect(facts.member.namedRoles.map(\.name) == ["Night", "Kitchen"])
                #expect(facts.bannerMedia != nil)
                // 1 January 2026, midnight in Greenwich.
                #expect(facts.joined == Date(timeIntervalSince1970: 1_767_225_600))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aProfileThatChangesStaysUntilTheNewOneIsThere() async throws {
        try await withProof { proof in
            try await proof.setMemberProfile(
                server: .primary, member: 1, profile: FfiProofProfile(description: "Bakes"))
            let session = try await proof.login(server: .primary)
            let member = try await id(of: "member-00001", session)
            try await withProfile(of: member, session) { profile in
                try await eventually { profile.facts?.about == "Bakes" }

                let hold = try await proof.holdProfiles(server: .primary)
                try await proof.setMemberProfile(
                    server: .primary, member: 1,
                    profile: FfiProofProfile(nickname: "Lia", description: "Cooks"))
                try await proof.setPresence(
                    server: .primary, member: 1, presence: .available, statusMessage: nil)
                try await hold.started()
                #expect(session.observeProfiles().snapshot().items.isEmpty)
                #expect(profile.facts?.about == "Bakes" && !profile.hasFailed)

                hold.release()
                try await eventually { profile.facts?.about == "Cooks" }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aProfileThatCouldNotBeReadCanBeReadAgain() async throws {
        try await withProofServer { proof, session in
            let member = try await id(of: "member-00001", session)
            try await proof.failNextProfiles(server: .primary)
            try await withProfile(of: member, session) { profile in
                try await eventually { profile.hasFailed }
                #expect(profile.facts == nil)
                profile.retry()
                #expect(!profile.hasFailed)
                try await eventually { profile.facts != nil }
                #expect(profile.facts?.about == nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewConnectionReadsTheProfileAgain() async throws {
        try await withProofServer { proof, session in
            let member = try await id(of: "member-00001", session)
            try await withProfile(of: member, session) { profile in
                try await eventually { profile.facts != nil }
                // Nobody tells the account of this.
                try await proof.setMemberProfile(
                    server: .primary, member: 1, profile: FfiProofProfile(description: "Bakes"))
                try await proof.disconnectGateway(server: .primary)
                try await eventually(within: .seconds(30)) { profile.facts?.about == "Bakes" }
            }
        }
    }

    @Test(arguments: [
        ("2026-01-01T00:00:00Z", 1_767_225_600.0), ("2026-01-01T00:00:00.123456Z", 1_767_225_600),
        ("2026-01-01T01:00:00.5+01:00", 1_767_225_600),
    ])
    func theDayOfJoiningIsRead(written: String, seconds: Double) {
        #expect(facts(memberSince: written).joined == Date(timeIntervalSince1970: seconds))
    }

    @Test(arguments: ["", "yesterday", "2026-13-41T00:00:00Z"])
    func aDayThatNobodyCanReadIsLeftOut(written: String) {
        #expect(facts(memberSince: written).joined == nil)
        #expect(facts(memberSince: nil).joined == nil)
    }

    @Test func wordsThatSayNothingAreNotShown() {
        #expect(facts(memberSince: nil, description: " \n").about == nil)
        let nameless = FfiRoleLabel(id: "1", name: " ", color: nil, rgb: nil)
        let named = FfiRoleLabel(id: "2", name: "Night", color: nil, rgb: nil)
        let member = FfiMemberItem(
            id: "3", username: nil, nickname: nil, roles: [nameless, named], banned: nil,
            nameColour: nil)
        #expect(member.namedRoles == [named])
        let listed = FfiListedMember(member: member, presence: .away, statusMessage: "")
        #expect(listed.status == nil)
    }

    @Test func theStatusThatIsHeardWinsWhileThePersonIsThere() {
        let read = facts(memberSince: nil, status: "From yesterday")
        func heard(_ presence: FfiPresenceMark?, _ status: String?) -> FfiListedMember {
            FfiListedMember(member: read.member, presence: presence, statusMessage: status)
        }
        #expect(shownStatus(heard: heard(.away, "Back at four"), read: read) == "Back at four")
        // It was taken back.
        #expect(shownStatus(heard: heard(.busy, nil), read: read) == nil)
        #expect(shownStatus(heard: heard(.offline, nil), read: read) == "From yesterday")
        #expect(shownStatus(heard: heard(nil, nil), read: read) == "From yesterday")
        #expect(shownStatus(heard: nil, read: nil) == nil)
    }

    private func facts(
        memberSince: String?, description: String? = nil, status: String? = nil
    ) -> FfiProfileItem {
        FfiProfileItem(
            member: FfiMemberItem(
                id: "1", username: nil, nickname: nil, roles: [], banned: nil, nameColour: nil),
            description: description, typingPhrase: nil, statusMessage: status,
            memberSince: memberSince, bannerMedia: nil)
    }
}
