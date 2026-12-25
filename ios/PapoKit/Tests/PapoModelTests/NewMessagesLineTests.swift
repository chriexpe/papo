import PapoFFI
import Testing

@testable import PapoModel

@Suite struct NewMessagesLineTests {
    private let unread = TimelineRow(id: .unread, content: .marker)

    private func row(_ id: String, isOwn: Bool = false) -> TimelineRow {
        let message = MessageRow(
            id: id, author: .unavailable, avatar: nil, isOwn: isOwn, sentAt: nil, isEdited: false,
            blocks: [], hidesText: false, attachments: [], embeds: [], reactions: [], reply: nil,
            highlight: nil, pending: nil, message: nil, writer: nil)
        return TimelineRow(id: .message(id), content: .message(message))
    }

    @Test func itStandsAboveTheFirstMessageAfterTheMark() {
        let line = NewMessagesLine()
            .showing([row("1"), unread, row("2"), row("3")], seesNewest: true)
        #expect(line.messageId == "2")
    }

    @Test func itNeverStandsAboveAnOwnMessage() {
        let opened = NewMessagesLine().showing([row("1")], seesNewest: true)
        let own = row("2", isOwn: true)
        #expect(opened.showing([row("1"), unread, own], seesNewest: false).messageId == nil)
        #expect(
            opened.showing([row("1"), unread, own, row("3")], seesNewest: false).messageId == "3")
    }

    @Test func itStandsAboveTheOldestSkippedMessageWhenTheMarkWasNotLoaded() {
        let opened = NewMessagesLine().showing([row("8")], seesNewest: true)
            .orAbove(skipped: nil, isBehind: false)
        #expect(opened.messageId == nil)
        let line = opened.orAbove(skipped: "3", isBehind: true)
        #expect(line.messageId == "3")
        // The oldest was read, and another one is the oldest that is left.
        #expect(line.orAbove(skipped: "4", isBehind: true).messageId == "3")
    }

    @Test func whatWasSkippedOnAnEarlierVisitIsNotNew() {
        let opened = NewMessagesLine().showing([row("8")], seesNewest: true)
            .orAbove(skipped: "3", isBehind: true)
        #expect(opened.messageId == nil)
        #expect(opened.orAbove(skipped: "4", isBehind: true).messageId == nil)
        #expect(opened.showing([unread, row("9")], seesNewest: false).messageId == "9")
    }
}
