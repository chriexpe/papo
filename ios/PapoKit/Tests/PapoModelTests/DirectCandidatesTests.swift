import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct DirectCandidatesTests {
    private func withCandidates(
        _ proof: FfiProductionProof,
        body: @MainActor (DirectCandidates, Direct) async throws -> Void
    ) async throws {
        try await withDirect(proof) { direct in
            let candidates = DirectCandidates(accounts: direct.accounts, open: direct.open)
            #expect(candidates.content == .loading)
            let following = Task { await candidates.follow() }
            try await body(candidates, direct)
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func everyoneButYouCanBeFoundByAPartOfTheirName() async throws {
        try await withProofServer(members: 3) { proof, session in
            try await withCandidates(proof) { candidates, _ in
                let everyone = ["member-00000", "member-00001", "member-00002"]
                try await eventually { candidates.names == everyone }

                candidates.search = " @MEMBER-00001"
                try await eventually { candidates.names == ["member-00001"] }
                candidates.search = "002"
                try await eventually { candidates.names == ["member-00002"] }
                candidates.search = "nobody at all"
                try await eventually { candidates.content == .nobody }
                candidates.search = ""
                try await eventually { candidates.names == everyone }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBlockedPersonIsNotOfferedUntilTheBlockIsTakenBack() async throws {
        try await withProofServer(members: 2) { proof, session in
            try await withCandidates(proof) { candidates, direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { candidates.names.count == 2 }
                try await direct.list.setBlocked(true, member, by: account)
                try await eventually { candidates.names == ["member-00000"] }
                try await direct.list.setBlocked(false, member, by: account)
                try await eventually { candidates.names.count == 2 }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func somebodyOnTwoServersIsThereForEachInTheServersOrder() async throws {
        try await withProofServer(members: 2) { proof, session in
            try await withCandidates(proof) { candidates, direct in
                try await eventually { candidates.names.count == 2 }
                let other = try await proof.login(server: .secondary)
                candidates.search = "00001"
                let expected = direct.accounts.servers.map(\.id)
                try await eventually { candidates.names == ["member-00001", "member-00001"] }
                #expect(expected == [session.account().serverId, other.account().serverId])
                #expect(candidates.people.map(\.account.serverId) == expected)
            }
        }
    }
}

extension DirectCandidates {
    fileprivate var people: [FfiDirectCandidate] {
        if case .people(let people) = content { people } else { [] }
    }

    fileprivate var names: [String] { people.map(\.name) }
}
