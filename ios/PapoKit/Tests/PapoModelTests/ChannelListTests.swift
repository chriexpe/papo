import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ChannelListTests {
    @Test(.timeLimit(.minutes(1)))
    func channelsArriveInOrderAndFollowARename() async throws {
        try await withProofServer { proof, session in
            let list = ChannelList()
            let following = Task { try await list.follow(session) }
            let seeded = proof.channelIds(server: .primary)
            try await eventually { Set(seeded).isSubset(of: Set(list.channels.map(\.id))) }
            #expect(list.isLoaded)
            #expect(list.channels.map(\.id).filter(seeded.contains) == seeded)

            #expect(try await proof.renameChannel(server: .primary, index: 1, name: "renamed"))
            try await eventually {
                list.channels.first { $0.id == seeded[1] }?.name == "renamed"
            }

            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewMessageMarksItsChannelUnread() async throws {
        try await withProofServer { proof, session in
            let list = ChannelList()
            let following = Task { try await list.follow(session) }
            let channel = proof.channelIds(server: .primary)[2]
            try await eventually { list.channels.contains { $0.id == channel } }
            let before = list.channels.first { $0.id == channel }

            _ = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
            try await eventually { list.channels.first { $0.id == channel } != before }

            following.cancel()
            try await following.value
        }
    }
}
