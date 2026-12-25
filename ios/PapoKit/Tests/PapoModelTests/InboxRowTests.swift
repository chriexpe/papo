import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct InboxRowTests {
    private static let person = "11111111-1111-4111-8111-111111111111"
    private static let webhook = "22222222-2222-4222-8222-222222222222"
    private static let names = MentionNames(names: [person: "Rowan"], nobody: "@unknown")

    private func row(
        content: String? = "Hello", authorId: String? = person, webhookId: String? = nil,
        outside: FfiExternalAuthor? = nil, isRead: Bool? = false
    ) throws -> InboxRow {
        let view = FfiNotificationRecordView(
            account: FfiAccountId(serverId: "server", userId: "me"), generation: 1, id: "one",
            messageId: "message", channelId: "channel", authorId: authorId, webhookId: webhookId,
            externalAuthor: outside, messageContent: content, read: isRead,
            createdAt: "2026-01-02T03:04:05.123456Z", actualMention: false)
        return try #require(InboxRow(view))
    }

    private func words(_ content: String?) throws -> String? {
        try row(content: content).words(Self.names, spoiler: "▮▮▮")
    }

    // MARK: What it says

    @Test func theTextIsOnOneLineWithNamesAndWithoutMarks() throws {
        let content = "**Look**, @mention(<@\(Self.person)>):\n\n- one\n- two"
        #expect(try words(content) == "Look, @Rowan: • one • two")
        #expect(try row(content: content).mentioned == [Self.person])
    }

    @Test(arguments: [nil, "", " \n "])
    func aMessageWithoutATextSaysNothing(content: String?) throws {
        #expect(try words(content) == nil)
    }

    @Test func hiddenWordsStayHidden() throws {
        #expect(try words("It was ||the butler|| again") == "It was ▮▮▮ again")
    }

    @Test func hiddenWordsStayHiddenWhenTheirEndWasCutOff() throws {
        let cut = String(("It was ||the butler, " + String(repeating: "x", count: 600)).prefix(512))
        #expect(try words(cut) == "It was ▮▮▮")
        let both = String(("||One|| and ||two " + String(repeating: "x", count: 600)).prefix(512))
        #expect(try words(both) == "▮▮▮ and ▮▮▮")
    }

    @Test func twoLinesThatHideNothingStay() throws {
        #expect(try words("a || b") == "a || b")
        let long = String(repeating: "x", count: 600) + " ||hidden||"
        #expect(try words(String(long.prefix(512))) == String(repeating: "x", count: 512))
    }

    @Test func whatNobodyKnowsToBeUnreadIsRead() throws {
        #expect(try row(isRead: nil).isRead)
        #expect(try !row(isRead: false).isRead)
        #expect(try row().madeAt == Date(timeIntervalSince1970: 1_767_323_045.123456))
    }

    // MARK: Who wrote it

    @Test func aPersonIsThemselves() throws {
        let row = try row()
        #expect(row.author == .person(userId: Self.person))
        #expect(row.avatar == .user(userId: Self.person))
    }

    @Test func anAppIsNotThePersonWhoAddedIt() throws {
        let row = try row(webhookId: Self.webhook)
        #expect(row.author == .app)
        #expect(row.avatar == .webhook(webhookId: Self.webhook))
    }

    @Test func nobodyIsMadeUp() throws {
        let row = try row(authorId: nil)
        #expect(row.author == .unavailable)
        #expect(row.avatar == nil)
    }

    @Test(arguments: [
        ("/users/\(person)/avatar", FfiAvatarOwner.user(userId: person)),
        ("/webhooks/\(webhook)/avatar", .webhook(webhookId: webhook)),
        ("https://pictures.example/users/\(person)/avatar", nil),
        ("/users/someone/avatar", nil),
        (nil, nil),
    ])
    func someoneOutsideHasOnlyAPictureThatTheServerPassesOn(
        address: String?, owner: FfiAvatarOwner?
    ) throws {
        let outside = FfiExternalAuthor(
            source: "elsewhere", id: "7", name: "Robin", avatarUrl: address, profileUrl: nil)
        let row = try row(webhookId: Self.webhook, outside: outside)
        #expect(row.author == .external(author: outside))
        #expect(row.avatar == owner)
    }
}
