import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct DeletedMessageTests {
    /// What plays in a message ends with it, and goes on when its row is only out of sight.
    @Test(.timeLimit(.minutes(1)))
    func aMessageThatIsOnlyNotLoadedWasNotDeleted() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let ids = try proof.messageIds(server: .primary, channel: 0)
            let oldest = try #require(ids.first)
            let newest = try #require(ids.last)
            // So that this device knows it.
            try await session.withDrawnConversation(channel) { window, _ in
                #expect(window.message(newest) != nil)
                #expect(await !window.wasDeleted(newest))
            }
            try await session.withDrawnConversation(channel, at: .messageId(oldest)) { window, _ in
                #expect(window.message(newest) == nil)
                #expect(await !window.wasDeleted(newest))

                #expect(try await proof.deleteMessage(server: .primary, id: newest))
                try await eventually { await window.wasDeleted(newest) }
                #expect(await !window.wasDeleted(oldest))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageWasDeletedOnceItsRowIsGone() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                let id = try #require(
                    try await proof.publishMessages(server: .primary, channel: 0, count: 1).first)
                try await eventually { window.message(id) != nil }
                #expect(await !window.wasDeleted(id))

                #expect(try await proof.deleteMessage(server: .primary, id: id))
                try await eventually { window.message(id) == nil }
                #expect(await window.wasDeleted(id))
            }
        }
    }
}
