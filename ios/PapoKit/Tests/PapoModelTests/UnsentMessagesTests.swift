import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct UnsentMessagesTests {
    @Test(.timeLimit(.minutes(1)))
    func aRejectedMessageCanBeSentAgainAndDiscarded() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withConversation(channelId: channel, at: .newest, config: .test) {
                window in
                let following = Task { try await window.follow() }
                @MainActor func unsent() -> FfiOperation? {
                    let rows = window.timeline.image?.rows ?? []
                    return rows.first { if case .unsent = $0.id { true } else { false } }?.message?
                        .pending
                }

                // The server has no such message to answer.
                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "to nobody") }
                composer.reply(to: .init(messageId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab"))
                composer.send()
                try await eventually { unsent()?.resending == .safe }
                let first = try #require(unsent())
                try await session.sendAgain(localId: first.id, accepting: .safe)
                try await eventually {
                    unsent().map { $0.attempts > first.attempts && $0.resending == .safe } ?? false
                }
                try await session.discardUnsent(localId: first.id)
                try await eventually { unsent() == nil }
                following.cancel()
                try await following.value
            }
        }
    }
}
