import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageAuthorTests {
    private func row(_ author: FfiAuthorIdentity, _ avatar: FfiAvatarOwner?) -> MessageRow {
        MessageRow(
            id: "1", author: author, avatar: avatar, isOwn: false, sentAt: nil, isEdited: false,
            blocks: [], hidesText: false, attachments: [], embeds: [], reactions: [], reply: nil,
            highlight: nil, pending: nil, message: nil, writer: nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func aPersonHasTheirPresentName() async throws {
        try await withProofServer { _, session in
            let people = People()
            let following = Task { try await people.follow(session) }
            let id = session.account().userId
            try await eventually { people.name(of: id) != nil }
            let author = people.author(of: row(.person(userId: id), .user(userId: id)))
            #expect(author.name == people.name(of: id) && !author.isApp)
            #expect(author.picture == .userAvatar(user: id))
            #expect(author.personId == id)
            let stranger = people.author(of: row(.person(userId: "gone"), nil))
            #expect(stranger.name == nil && stranger.personId == nil)
            following.cancel()
            try await following.value
        }
    }

    @Test func anAppIsMarkedAlsoWhenItSpeaksForSomeone() {
        let outside = FfiExternalAuthor(
            source: "forum", id: "7", name: "Ana", avatarUrl: nil, profileUrl: nil)
        let speaking = People().author(
            of: row(.external(author: outside), .webhook(webhookId: "w")))
        #expect(speaking.name == "Ana" && speaking.isApp && speaking.personId == nil)
        #expect(speaking.picture == .webhookAvatar(webhook: "w"))

        let app = People().author(of: row(.app, nil))
        #expect(app.name == nil && app.isApp && app.picture == nil)
        let nobody = People().author(of: row(.unavailable, .unavailable))
        #expect(nobody.name == nil && !nobody.isApp && nobody.picture == nil)
    }
}
