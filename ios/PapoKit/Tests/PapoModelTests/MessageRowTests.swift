import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct MessageRowTests {
    private func row(
        _ id: String, by writer: MessageRow.Writer? = .account("ana"), at seconds: Double?,
        reply: MessageRow.Reply? = nil
    ) -> TimelineRow {
        let message = MessageRow(
            id: id, author: .unavailable, avatar: nil, isOwn: false,
            sentAt: seconds.map { Date(timeIntervalSince1970: $0) }, isEdited: false, blocks: [],
            hidesText: false, attachments: [], embeds: [], reactions: [], reply: reply,
            highlight: nil, pending: nil, message: nil, writer: writer)
        return TimelineRow(id: .message(id), content: .message(message))
    }

    private func continues(_ first: TimelineRow, _ second: TimelineRow) -> Bool {
        [first, second].continuesGroup(at: 1)
    }

    @Test func oneAuthorsMessagesWithinFiveMinutesAreOneGroup() {
        #expect(continues(row("1", at: 1000), row("2", at: 1299)))
        #expect(!continues(row("1", at: 1000), row("2", at: 1300)))
        // A message still unsent carries this device's clock, which may be behind the server's.
        #expect(continues(row("1", at: 1000), row("2", at: 990)))
        #expect(!continues(row("1", at: 1000), row("2", by: .account("bia"), at: 1001)))
        #expect(!continues(row("1", at: nil), row("2", at: nil)))
        #expect(![row("1", at: 1000)].continuesGroup(at: 0))
    }

    @Test func aReplyContinuesAGroup() {
        let reply = MessageRow.Reply(original: .deleted, messageId: "0")
        #expect(continues(row("1", at: 1000), row("2", at: 1001, reply: reply)))
        #expect(continues(row("1", at: 1000, reply: reply), row("2", at: 1001)))
    }

    @Test func bridgedMessagesAreGroupedByTheirRealAuthor() {
        let ana = MessageRow.Writer.outside(source: "forum", id: "7")
        let bia = MessageRow.Writer.outside(source: "forum", id: "8")
        #expect(continues(row("1", by: ana, at: 1000), row("2", by: ana, at: 1001)))
        #expect(!continues(row("1", by: ana, at: 1000), row("2", by: bia, at: 1001)))
        #expect(!continues(row("1", by: nil, at: 1000), row("2", by: nil, at: 1001)))
    }

    @Test func aDayAndTheNewMessagesLinePartAGroupButTheUnreadMarkDoesNot() {
        let first = row("1", at: 1000)
        let second = row("2", at: 1001)
        let unread = TimelineRow(id: .unread, content: .marker)
        let day = TimelineRow(id: .day(before: "2"), content: .day(1))
        #expect([first, unread, second].continuesGroup(at: 2))
        #expect(![first, unread, second].continuesGroup(at: 2, divider: "2"))
        #expect(![first, day, second].continuesGroup(at: 2))
        #expect(![first, day, second].continuesGroup(at: 1))
    }

    @Test func theNewMessagesLinePartsTheRowsOfTheList() {
        let rows = [row("1", at: 1000), row("2", at: 1001), row("3", at: 1002)]
        #expect(rows.listRows(newLine: nil).map(\.continuesGroup) == [false, true, true])
        #expect(rows.listRows(newLine: nil).allSatisfy { !$0.showsNewLine })
        #expect(rows.listRows(newLine: "2").map(\.continuesGroup) == [false, false, true])
        #expect(rows.listRows(newLine: "2").map(\.showsNewLine) == [false, true, false])
    }

    @Test(arguments: [
        ("2026-01-02T03:04:05Z", 0.0),
        ("2026-01-02T03:04:05.250000Z", 0.25),
        ("2026-01-02T03:04:05.250+00:00", 0.25),
        ("2026-01-02T00:04:05-03:00", 0.0),
    ])
    func serverTimesAreReadWithAnyPrecisionAndOffset(text: String, fraction: Double) throws {
        let time = try #require(Date(serverTime: text))
        #expect(abs(time.timeIntervalSince1970 - (1_767_323_045 + fraction)) < 0.001)
        #expect(Date(serverTime: "yesterday") == nil)
    }
}
