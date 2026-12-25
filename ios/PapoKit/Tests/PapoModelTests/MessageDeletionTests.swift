import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageDeletionTests {
    /// Writes a message in the proof server's first channel and waits until the server has it.
    private func sendOwn(
        _ text: String, with composer: Composer, in window: ConversationWindow
    ) async throws -> MessageRow {
        composer.editText { $0.edit(to: text) }
        composer.send()
        @MainActor func arrived() -> MessageRow? {
            let newest = window.timeline.image?.rows.last?.message
            return newest.flatMap { $0.isOwn && $0.pending == nil ? $0 : nil }
        }
        try await eventually { arrived() != nil }
        return try #require(arrived())
    }

    private func row(_ id: String, in window: ConversationWindow) -> MessageRow? {
        window.timeline.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
    }

    @Test(.timeLimit(.minutes(1)))
    func anOwnMessageGoesForEveryone() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                let composer = try Composer(session: session, channelId: channel)
                let own = try await sendOwn("a slip", with: composer, in: window)
                try await session.delete(messageId: own.id, channelId: channel)
                try await eventually { row(own.id, in: window) == nil }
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
                try await eventually { row(id, in: window)?.deletion == .failed }

                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "next") }
                composer.send()
                @MainActor func newest() -> MessageRow? {
                    window.timeline.image?.rows.last?.message
                }
                try await eventually { newest()?.sendState == .queued }

                let first = try #require(row(id, in: window)?.pending)
                try await session.deleteAgain(localId: first.id)
                try await eventually {
                    guard let again = row(id, in: window), let pending = again.pending else {
                        return false
                    }
                    return pending.attempts > first.attempts && again.deletion == .failed
                }
                #expect(newest()?.sendState == .queued)

                try await session.discardUnsent(localId: first.id)
                try await eventually { newest().map { $0.isOwn && $0.pending == nil } ?? false }
                #expect(row(id, in: window) != nil)
                #expect(row(id, in: window)?.deletion == nil)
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
                let own = try await sendOwn("a slip", with: composer, in: window)
                #expect(allowances.actions(for: own)?.delete == .author)
                #expect(own.menu(allowed: allowances.actions(for: own)).last == [.offer(.delete)])

                try await proof.setGatewayAvailable(server: .primary, available: false)
                try await proof.disconnectGateway(server: .primary)
                try await eventually { allowances.actions(for: own)?.reply == false }
                try await session.delete(messageId: own.id, channelId: channel)
                try await eventually { row(own.id, in: window)?.deletion == .underWay }
                let going = try #require(row(own.id, in: window))
                #expect(allowances.actions(for: going)?.delete == nil)

                try await proof.setGatewayAvailable(server: .primary, available: true)
                try await eventually(within: .seconds(30)) { row(own.id, in: window) == nil }
                await composer.saveNow()
            }
            permissions.cancel()
            try await permissions.value
        }
    }
}
