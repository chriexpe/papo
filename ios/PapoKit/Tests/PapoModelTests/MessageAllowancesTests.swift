import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageAllowancesTests {
    @Test(.timeLimit(.minutes(1)))
    func whatSomeoneElseWroteAllowsNothingWhileThePermissionsAreUnknown() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let allowances = MessageAllowances(session: session, channelId: channel)
            try await session.withDrawnConversation(channel) { window, _ in
                let row = try #require(window.timeline.image?.rows.last?.message)
                #expect(allowances.actions(for: row)?.reply == false)

                let following = Task { await allowances.follow() }
                try await eventually { allowances.actions(for: row)?.reply == true }
                #expect(allowances.actions(for: row)?.edit == false)

                try await proof.setGatewayAvailable(server: .primary, available: false)
                try await proof.disconnectGateway(server: .primary)
                try await eventually { allowances.actions(for: row)?.reply == false }
                #expect(allowances.actions(for: row)?.delete == nil)
                following.cancel()
                await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatIsNotSentAllowsNothing() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let allowances = MessageAllowances(session: session, channelId: channel)
            try await session.withDrawnConversation(channel) { window, _ in
                @MainActor func newest() -> MessageRow? {
                    window.timeline.image?.rows.last?.message
                }
                let hold = try await proof.holdSend(server: .primary, channel: 0)
                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "hello") }
                composer.send()
                try await eventually { newest()?.sendState == .sending }
                #expect(newest().flatMap(allowances.actions(for:)) == nil)
                hold.release()
                try await eventually { newest().map { $0.isOwn && $0.pending == nil } ?? false }
                #expect(newest().flatMap(allowances.actions(for:))?.delete == .author)
                await composer.saveNow()
            }
        }
    }
}
