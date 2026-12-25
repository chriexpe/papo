import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageDeletionTests {
    @Test(.timeLimit(.minutes(1)))
    func anOwnMessageGoesForEveryone() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                let composer = try Composer(session: session, channelId: channel)
                let own = try await window.arrival(of: "a slip", from: composer)
                try await session.delete(messageId: own.id, channelId: channel)
                try await eventually { window.message(own.id) == nil }
                #expect(!(try proof.messageIds(server: .primary, channel: 0).contains(own.id)))
                await composer.saveNow()
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedDeletionHoldsLaterMessagesBackUntilItIsDismissed() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                // By someone else, and the server lets nobody delete those.
                let id = try #require(window.timeline.messageIds.last)
                try await session.delete(messageId: id, channelId: channel)
                try await eventually { window.message(id)?.deletion == .failed }

                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "next") }
                composer.send()
                try await eventually { window.newestMessage?.sendState == .queued }

                let first = try #require(window.message(id)?.pending)
                try await session.changeAgain(localId: first.id)
                try await eventually {
                    guard let again = window.message(id), let pending = again.pending else {
                        return false
                    }
                    return pending.attempts > first.attempts && again.deletion == .failed
                }
                #expect(window.newestMessage?.sendState == .queued)

                try await session.discardUnsent(localId: first.id)
                try await eventually {
                    window.newestMessage.map { $0.isOwn && $0.pending == nil } ?? false
                }
                #expect(window.message(id) != nil)
                #expect(window.message(id)?.deletion == nil)
                await composer.saveNow()
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutAConnectionTheDeletionWaitsAndTheMessageCannotBeDeletedTwice() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let allowances = MessageAllowances(session: session, channelId: channel)
            let permissions = Task { try await allowances.follow() }
            try await session.withDrawnConversation(channel) { window, _ in
                let composer = try Composer(session: session, channelId: channel)
                let own = try await window.arrival(of: "a slip", from: composer)
                #expect(allowances.actions(for: own)?.delete == .author)
                #expect(own.menu(allowed: allowances.actions(for: own)).last == [.offer(.delete)])

                try await proof.setGatewayAvailable(server: .primary, available: false)
                try await proof.disconnectGateway(server: .primary)
                try await eventually { allowances.actions(for: own)?.reply == false }
                try await session.delete(messageId: own.id, channelId: channel)
                try await eventually { window.message(own.id)?.deletion == .underWay }
                let going = try #require(window.message(own.id))
                #expect(allowances.actions(for: going)?.delete == nil)

                try await proof.setGatewayAvailable(server: .primary, available: true)
                try await eventually(within: .seconds(30)) { window.message(own.id) == nil }
                await composer.saveNow()
            }
            permissions.cancel()
            try await permissions.value
        }
    }
}
