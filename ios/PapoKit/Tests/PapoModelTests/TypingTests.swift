import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct TypingTests {
    /// Lends what an account hears of its first two channels.
    private func withTyping(
        body: @MainActor (FfiProductionProof, @MainActor (Int) -> TypingLine?) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            try await eventually { account.people.members.count > 4 }
            let channels = proof.channelIds(server: .primary)
            try await body(proof) { index in
                account.typing.line(in: channels[index], among: account.people, nobody: "Someone")
            }
            following.cancel()
            await following.value
            #expect(
                account.typing.line(in: channels[0], among: account.people, nobody: "") == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func everyoneWhoTypesInAConversationIsNamedInAlphabeticalOrder() async throws {
        try await withTyping { proof, line in
            #expect(line(0) == nil)
            try await proof.setTyping(server: .primary, channel: 0, member: 3, isTyping: true)
            try await eventually { line(0) == .one(name: "member-00003") }
            for member: UInt32 in [4, 1] {
                try await proof.setTyping(
                    server: .primary, channel: 0, member: member, isTyping: true)
            }
            try await eventually {
                line(0) == .several(names: "member-00001, member-00003, member-00004")
            }
            #expect(line(1) == nil)

            for member: UInt32 in [3, 4] {
                try await proof.setTyping(
                    server: .primary, channel: 0, member: member, isTyping: false)
            }
            try await eventually { line(0) == .one(name: "member-00001") }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPersonsOwnWordsAreSaidOnlyWhileNobodyElseTypes() async throws {
        try await withTyping { proof, line in
            try await proof.setTypingPhrase(server: .primary, member: 2, phrase: "is on it")
            try await proof.setTyping(server: .primary, channel: 1, member: 2, isTyping: true)
            try await eventually { line(1) == .phrase(name: "member-00002", "is on it") }
            try await proof.setTyping(server: .primary, channel: 1, member: 1, isTyping: true)
            try await eventually { line(1) == .several(names: "member-00001, member-00002") }

            try await proof.setTyping(server: .primary, channel: 1, member: 1, isTyping: false)
            try await proof.setTypingPhrase(server: .primary, member: 2, phrase: "")
            try await eventually { line(1) == .one(name: "member-00002") }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aLostConnectionEndsAllTyping() async throws {
        try await withTyping { proof, line in
            try await proof.setTyping(server: .primary, channel: 0, member: 1, isTyping: true)
            try await eventually { line(0) != nil }
            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            // Sooner than typing would end by itself, which takes ten seconds.
            try await eventually(within: .seconds(5)) { line(0) == nil }
        }
    }
}
