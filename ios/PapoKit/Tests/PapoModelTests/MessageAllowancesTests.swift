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

                let following = Task { try await allowances.follow() }
                try await eventually { allowances.actions(for: row)?.reply == true }
                #expect(allowances.actions(for: row)?.edit == false)

                try await proof.setGatewayAvailable(server: .primary, available: false)
                try await proof.disconnectGateway(server: .primary)
                try await eventually { allowances.actions(for: row)?.reply == false }
                #expect(allowances.actions(for: row)?.delete == nil)

                try await proof.setGatewayAvailable(server: .primary, available: true)
                try await eventually(within: .seconds(30)) {
                    allowances.actions(for: row)?.reply == true
                }
                following.cancel()
                try await following.value
                #expect(allowances.actions(for: row)?.reply == false)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatMayBeGoneAllowsNothingButOneThatWasKeptDoes() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let allowances = MessageAllowances(session: session, channelId: channel)
            let following = Task { try await allowances.follow() }
            try await session.withDrawnConversation(channel) { window, _ in
                let row = try #require(window.timeline.image?.rows.last?.message)
                try await eventually { allowances.actions(for: row)?.reply == true }
                #expect(allowances.actions(for: row.deleting(.unknown))?.reply == false)
                #expect(allowances.actions(for: row.deleting(.failed))?.reply == true)
            }
            following.cancel()
            try await following.value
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
                #expect(newest().flatMap { allowances.actions(for: $0) } == nil)
                hold.release()
                try await eventually { newest().map { $0.isOwn && $0.pending == nil } ?? false }
                #expect(newest().flatMap { allowances.actions(for: $0) }?.delete == .author)
                await composer.saveNow()
            }
        }
    }
}

extension MessageRow {
    /// The same message with a deletion that came as far as `state`.
    fileprivate func deleting(_ state: FfiOperationState) -> MessageRow {
        let deletion = FfiOperation(
            id: "2", channelId: "3", kind: .delete(target: .remote(id: id)), state: state,
            attempts: 1, dependsOn: nil, failure: nil, messageId: nil, historyProjected: false,
            message: nil, createdAtUs: 0)
        return MessageRow(
            id: id, author: author, avatar: avatar, isOwn: isOwn, sentAt: sentAt,
            isEdited: isEdited, blocks: blocks, hidesText: hidesText, attachments: attachments,
            embeds: embeds, reactions: reactions, reply: reply, highlight: highlight,
            pending: deletion, message: message, writer: writer)
    }
}
