import Observation
import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct DirectStandingTests {
    /// Follows the standing of the conversation with member 1.
    private func withStanding(
        _ proof: FfiProductionProof, _ session: FfiSession,
        body: @MainActor (DirectStanding, Direct, OpenAccount, String) async throws -> Void
    ) async throws {
        let ids = try await proof.setDirectConversations(server: .primary, members: [1])
        try await withDirect(proof) { direct in
            let (account, member) = try await direct.account(of: session)
            try await eventually { direct.ids == ids }
            let standing = DirectStanding(of: account, channelId: ids[0])
            let following = Task { await standing.follow(member, in: direct.list) }
            try await body(standing, direct, account, member)
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusalShowsAlthoughTheConversationIsStillListed() async throws {
        try await withProofServer { proof, session in
            try await proof.refuseNextDirectLookup(server: .primary, member: 1)
            try await withStanding(proof, session) { standing, direct, _, member in
                try await eventually { standing.barrier(with: member) == .refused }
                #expect(!direct.ids.isEmpty)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNextConnectionAsksAgain() async throws {
        try await withProofServer { proof, session in
            try await proof.refuseNextDirectLookup(server: .primary, member: 1)
            try await withStanding(proof, session) { standing, _, _, member in
                try await eventually { standing.barrier(with: member) == .refused }
                try await proof.disconnectGateway(server: .primary)
                try await eventually { standing.barrier(with: member) == nil }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageFromThemEndsARefusal() async throws {
        try await withProofServer { proof, session in
            try await proof.refuseNextDirectLookup(server: .primary, member: 1)
            try await withStanding(proof, session) { standing, _, _, member in
                try await eventually { standing.barrier(with: member) == .refused }
                _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
                try await eventually { standing.barrier(with: member) == nil }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func yourOwnBlockGoesBeforeARefusalAndItsEndAsksAgain() async throws {
        try await withProofServer { proof, session in
            try await proof.refuseNextDirectLookup(server: .primary, member: 1)
            try await withStanding(proof, session) { standing, direct, account, member in
                try await eventually { standing.barrier(with: member) == .refused }
                try await direct.list.setBlocked(true, member, by: account)
                #expect(standing.barrier(with: member) == .youBlocked)
                try await direct.list.setBlocked(false, member, by: account)
                try await eventually { standing.barrier(with: member) == nil }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEndingBlockBarsUntilTheConversationIsBack() async throws {
        try await withProofServer { proof, session in
            try await withStanding(proof, session) { standing, direct, account, member in
                try await direct.list.setBlocked(true, member, by: account)
                _ = try await proof.setDirectConversations(server: .primary, members: [])
                try await eventually { direct.ids.isEmpty }

                var wasOpenWithoutConversation = false
                let watching = Task {
                    for await (isBarred, isListed) in Observations({
                        (standing.barrier(with: member) != nil, !direct.ids.isEmpty)
                    }) where !isBarred && !isListed {
                        wasOpenWithoutConversation = true
                    }
                }
                try await direct.list.setBlocked(false, member, by: account)
                #expect(standing.barrier(with: member) == nil && !direct.ids.isEmpty)
                watching.cancel()
                await watching.value
                #expect(!wasOpenWithoutConversation)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingBarsAChannel() async throws {
        try await withProofServer { proof, session in
            let standing = DirectStanding(
                of: OpenAccount(session), channelId: proof.channelIds(server: .primary)[0])
            await standing.follow(nil, in: DirectList())
            #expect(standing.barrier(with: nil) == nil)
        }
    }
}
