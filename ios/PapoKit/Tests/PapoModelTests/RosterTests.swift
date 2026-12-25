import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct RosterTests {
    private func withRoster(
        _ session: FfiSession, body: @MainActor (Roster) async throws -> Void
    ) async throws {
        let roster = Roster()
        #expect(roster.listing == .loading && roster.count == nil)
        let following = Task { try await roster.follow(session) }
        try await body(roster)
        following.cancel()
        try await following.value
    }

    /// The names of those who are there and of those who are not; nil while that is not known.
    private func groups(_ roster: Roster) -> (online: [String?], offline: [String?])? {
        guard case .grouped(let online, let offline) = roster.listing else { return nil }
        return (online.map(\.member.username), offline.map(\.member.username))
    }

    @Test(.timeLimit(.minutes(1)))
    func whoIsAwayOrBusyIsStillThere() async throws {
        try await withProof { proof in
            try await proof.setPresence(
                server: .primary, member: 2, presence: .away, statusMessage: "Back at four")
            try await proof.setPresence(
                server: .primary, member: 3, presence: .busy, statusMessage: nil)
            let session = try await proof.login(server: .primary)
            try await withRoster(session) { roster in
                try await eventually { groups(roster)?.online.count == 3 }
                let online = try #require(groups(roster)?.online)
                #expect(online.contains("member-00002") && online.contains("member-00003"))
                #expect(groups(roster)?.offline.contains("member-00001") == true)
                #expect(roster.onlineCount == 3 && roster.count == 9)

                guard case .grouped(let there, let away) = roster.listing else { return }
                let resting = try #require(
                    there.first { $0.member.username == "member-00002" })
                #expect(roster[resting.member.id] == resting)
                #expect(resting.presence == .away && resting.status == "Back at four")
                let busy = there.first { $0.member.username == "member-00003" }
                #expect(busy?.presence == .busy && busy?.status == nil)
                #expect(away.allSatisfy { $0.presence == .offline })
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func someoneWhoLeavesGoesToTheOthers() async throws {
        try await withProofServer { proof, session in
            try await withRoster(session) { roster in
                try await eventually { roster.onlineCount == 1 }
                try await proof.setPresence(
                    server: .primary, member: 1, presence: .available, statusMessage: nil)
                try await eventually { groups(roster)?.online.contains("member-00001") == true }
                try await proof.setPresence(
                    server: .primary, member: 1, presence: .offline, statusMessage: nil)
                try await eventually { groups(roster)?.offline.contains("member-00001") == true }
                #expect(roster.onlineCount == 1)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutAConnectionEveryoneIsListedByNameAndNobodyIsMarked() async throws {
        try await withProofServer { proof, session in
            try await proof.setPresence(
                server: .primary, member: 5, presence: .away, statusMessage: "Back at four")
            try await withRoster(session) { roster in
                try await eventually { roster.onlineCount == 2 }
                try await proof.setGatewayAvailable(server: .primary, available: false)
                try await proof.disconnectGateway(server: .primary)
                try await eventually {
                    if case .ungrouped = roster.listing { true } else { false }
                }
                guard case .ungrouped(let everyone) = roster.listing else { return }
                let names = everyone.compactMap(\.member.username)
                #expect(names.count == 9 && names == names.sorted())
                #expect(everyone.allSatisfy { $0.presence == nil && $0.status == nil })
                #expect(roster.count == 9 && roster.onlineCount == nil)

                try await proof.setGatewayAvailable(server: .primary, available: true)
                try await eventually(within: .seconds(30)) { roster.onlineCount == 2 }
                #expect(groups(roster)?.online.contains("member-00005") == true)
            }
        }
    }
}
