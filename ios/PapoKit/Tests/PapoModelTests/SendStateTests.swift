import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct SendStateTests {
    @Test(.timeLimit(.minutes(1)))
    func aMessageSaysHowFarItHasComeUntilTheServerHasIt() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                @MainActor func newest() -> MessageRow? { state.image?.rows.last?.message }
                #expect(newest()?.sendState == nil)

                let hold = try await proof.holdSend(server: .primary, channel: 0)
                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "hello") }
                composer.send()
                try await eventually { newest()?.sendState == .sending }
                hold.release()
                try await eventually { newest().map { $0.isOwn && $0.pending == nil } ?? false }
                #expect(newest()?.sendState == nil)

                // The server has no such message to answer.
                composer.editText { $0.edit(to: "to nobody") }
                composer.reply(to: .init(messageId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab"))
                composer.send()
                try await eventually { newest()?.sendState == .refused }

                await composer.saveNow()
                following.cancel()
                try await following.value
            }
        }
    }
}
