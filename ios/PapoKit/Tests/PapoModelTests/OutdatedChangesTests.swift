import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct OutdatedChangesTests {
    private func change(
        _ id: String, _ kind: FfiOperationKind, _ state: FfiOperationState,
        failure: FfiOperationFailure? = nil
    ) -> FfiOperation {
        FfiOperation(
            id: id, channelId: "channel", kind: kind, state: state, attempts: 1, dependsOn: nil,
            failure: failure, messageId: nil, historyProjected: false, message: nil, createdAtUs: 0)
    }

    private func outdated(_ operations: [FfiOperation]) -> [String] {
        FfiOutgoingSnapshot(
            account: nil, version: 1, operations: operations, uploadProgress: nil, fault: nil
        ).outdatedChanges.map(\.id)
    }

    private func edit(_ messageId: String) -> FfiOperationKind {
        .edit(target: .remote(id: messageId), content: "text", embeds: nil)
    }

    private func deletion(_ messageId: String) -> FfiOperationKind {
        .delete(target: .remote(id: messageId))
    }

    @Test func aFailedChangeIsOutdatedOnceTheSameMessageIsChangedAgain() {
        #expect(
            outdated([
                change("1", edit("a"), .failed), change("2", edit("b"), .unknown),
                change("3", deletion("a"), .queued), change("4", edit("b"), .failed),
            ]) == ["1", "2"])
    }

    @Test func aChangeThatIsOnItsWayOrTheNewestIsNot() {
        #expect(
            outdated([
                change("1", edit("a"), .sending), change("2", edit("a"), .queued),
                change("3", deletion("b"), .failed), change("4", edit("c"), .unknown),
            ]).isEmpty)
    }

    @Test func anEditIsOutdatedWhenItsMessageIsGoneButNotWhenItWasRefused() {
        #expect(
            outdated([
                change("1", edit("a"), .failed, failure: .rejected(status: 404)),
                change("2", edit("b"), .failed, failure: .rejected(status: 403)),
            ]) == ["1"])
    }

    /// The window drops the change by itself.
    @Test(.timeLimit(.minutes(1)))
    func aFailedChangeGoesWithItsMessage() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                let refused = try #require(window.timeline.messageIds.last)
                try await session.edit(messageId: refused, channelId: channel, text: "not mine")
                try await eventually { window.message(refused)?.edit == .failed }
                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "next") }
                composer.send()
                try await eventually { window.newestMessage?.sendState == .queued }

                #expect(try await proof.deleteMessage(server: .primary, id: refused))
                try await eventually {
                    window.newestMessage.map { $0.isOwn && $0.pending == nil } ?? false
                }
                await composer.saveNow()
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatIsSentAfterwardsIsNotHeldBack() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                let composer = try Composer(session: session, channelId: channel)
                let ids = window.timeline.messageIds.suffix(2)
                let gone = try #require(ids.first)
                let refused = try #require(ids.last)
                #expect(try await proof.deleteMessage(server: .primary, id: gone))
                try await session.edit(messageId: gone, channelId: channel, text: "too late")
                try await session.edit(messageId: refused, channelId: channel, text: "not mine")
                composer.editText { $0.edit(to: "next") }
                composer.send()
                try await eventually { window.newestMessage?.sendState == .queued }

                let dropping = Task { try await session.dropOutdatedChanges() }
                // The second one waits for the person, who changes their mind.
                try await eventually { window.message(refused)?.edit == .failed }
                try await session.discardUnsent(
                    localId: try #require(window.message(refused)?.pending?.id))
                try await eventually {
                    window.newestMessage.map { $0.isOwn && $0.pending == nil } ?? false
                }
                dropping.cancel()
                try await dropping.value
                await composer.saveNow()
            }
        }
    }
}
