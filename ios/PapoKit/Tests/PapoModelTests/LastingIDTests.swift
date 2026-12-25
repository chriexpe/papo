import PapoFFI
import Testing

@testable import PapoModel

@Suite struct LastingIDTests {
    private func row(_ id: String, _ pending: FfiOperation?) -> MessageRow {
        MessageRow(
            id: id, author: .unavailable, avatar: nil, isOwn: true, sentAt: nil, isEdited: false,
            blocks: [], hidesText: false, attachments: [], embeds: [], reactions: [], reply: nil,
            highlight: nil, pending: pending, message: nil, writer: nil)
    }

    private func operation(_ kind: FfiOperationKind, messageId: String?) -> FfiOperation {
        FfiOperation(
            id: "local", channelId: "channel", kind: kind, state: .sent, attempts: 1,
            dependsOn: nil, failure: nil, messageId: messageId, historyProjected: false,
            message: nil, createdAtUs: 0)
    }

    /// A video that was started in the first of its rows goes on in the second.
    @Test func aSentMessageKeepsItsIDWhenTheRowOfTheServersTakesItsPlace() {
        let sent = FfiOperationKind.message(
            message: FfiOutgoingMessage(
                content: "", replyTo: nil, embeds: [], attachments: [], gif: nil, emoji: [],
                notifyReply: nil))
        #expect(row("local", operation(sent, messageId: nil)).lastingId == "local")
        #expect(row("local", operation(sent, messageId: "7")).lastingId == "7")
        #expect(row("7", nil).lastingId == "7")
    }

    @Test func aChangeOfAMessageIsNotTheMessage() {
        let deletion = FfiOperationKind.delete(target: .remote(id: "7"))
        #expect(row("7", operation(deletion, messageId: nil)).lastingId == "7")
    }
}
