import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct MessageOffersTests {
    /// A message that the server has, saying `source`.
    private func row(
        _ source: String, pending: FfiOperation? = nil, attachments: [FfiAttachment] = []
    ) -> MessageRow {
        let blocks = parseMessageContent(source: source).blocks()
        return MessageRow(
            id: "1", author: .unavailable, avatar: nil, isOwn: false, sentAt: nil, isEdited: false,
            blocks: blocks, links: blocks.links, hidesText: false, attachments: attachments,
            embeds: [],
            reactions: [], reply: nil, highlight: nil, pending: pending, message: nil, writer: nil)
    }

    @Test func aMessageOffersToCopyItsTextEachLinkAndItsID() {
        let row = row("see https://a.example")
        #expect(
            row.menu(allowed: nil) == [
                [.offer(.copyText)],
                [.link(row.links[0]), .offer(.copyMarkdown), .offer(.copyId)],
            ])
        #expect(row.links[0].offers == [.openLink(row.links[0].url), .copyLink(row.links[0].url)])
    }

    @Test func aMessageWithoutTextOffersOnlyItsID() {
        #expect(row("").menu(allowed: nil) == [[.offer(.copyId)]])
    }

    /// Photos takes no WebM and no sounds. Pictures are saved from their viewer, and an ordinary file is
    /// opened.
    @Test func whatPhotosTakesIsSavedAndEverythingElseThatPlaysIsShared() {
        func file(
            _ mimeType: String, _ kind: FfiAttachmentKind, name: String? = nil
        ) -> FfiAttachment {
            FfiAttachment(
                id: "1", mimeType: mimeType, originalFileName: name, sizeBytes: nil, width: nil,
                height: nil, thumbnailId: nil, thumbnailWidth: nil, thumbnailHeight: nil,
                createdAt: nil, moderationStatus: nil, spoiler: nil, kind: kind,
                mediaSize: .unknown, moderation: .clean, hiddenUntilRevealed: false)
        }
        let films = [
            file("video/mp4", .video), file("application/octet-stream", .video, name: "Film.MOV"),
        ]
        let webM = file("video/webm", .video)
        let sounds = [
            file("application/ogg", .audio), file("video/mp4", .audio, name: "Song.m4a"),
        ]
        let others = [file("image/png", .image), file("application/pdf", .file)]
        #expect(
            row("", attachments: [films[0], sounds[0], others[0], webM, films[1], sounds[1]])
                .menu(allowed: nil) == [
                    [
                        .offer(.saveVideos(films)), .offer(.shareVideos([webM])),
                        .offer(.shareSounds(sounds)), .offer(.copyId),
                    ]
                ])
        #expect(row("", attachments: others).menu(allowed: nil) == [[.offer(.copyId)]])
    }

    @Test func replyingAndEditingComeFirstAndDeletingLastWhereTheyAreAllowed() {
        let all = row("hello").menu(allowed: .only(reply: true, edit: true, delete: .author))
        #expect(all.first == [.offer(.reply), .offer(.edit), .offer(.copyText)])
        #expect(all.last == [.offer(.delete)])
        #expect(row("").menu(allowed: .only(reply: true)).first == [.offer(.reply)])
        #expect(row("hello").menu(allowed: .only(delete: .moderator)).last == [.offer(.delete)])
        #expect(row("hello").menu(allowed: .only()) == row("hello").menu(allowed: nil))
    }

    @Test func pinningStandsBeforeCopyingAndTurnsIntoUnpinning() {
        let menu = row("hello").menu(allowed: .only(edit: true, pin: .pin))
        #expect(menu.first == [.offer(.edit), .offer(.pin), .offer(.copyText)])
        #expect(row("").menu(allowed: .only(pin: .unpin)).first == [.offer(.unpin)])
        #expect(row("hello").menu(allowed: .only(pin: .unsupported)).first == [.offer(.copyText)])
    }

    @Test func amongPinsAMessageCanBeUnpinnedAndCopied() {
        let allowed = FfiMessageActions.only(
            reply: true, edit: true, viewReactions: true, pin: .unpin, delete: .author)
        #expect(
            row("hello").menu(allowed: allowed.amongPins) == [
                [.offer(.unpin), .offer(.copyText)], [.offer(.copyMarkdown), .offer(.copyId)],
            ])
    }

    @Test func whoReactedIsOfferedAfterEverythingToCopy() {
        let menu = row("").menu(allowed: .only(viewReactions: true))
        #expect(menu == [[.offer(.copyId), .offer(.viewReactions)]])
    }

    /// The line under it offers to try again. A second deletion would wait behind the first.
    @Test func aDeletionThatFailedIsNotOfferedAnew() {
        let failed = FfiOperation(
            id: "2", channelId: "3", kind: .delete(target: .remote(id: "1")), state: .failed,
            attempts: 1, dependsOn: nil, failure: nil, messageId: nil, historyProjected: false,
            message: nil, createdAtUs: 0)
        let menu = row("hello", pending: failed).menu(allowed: .only(delete: .author))
        #expect(!menu.contains([.offer(.delete)]))
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnsentMessageOffersNoIDAndWaitsForADecisionOnlyWhenItDidNotGo() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withDrawnConversation(channel) { window, _ in
                @MainActor func newest() -> MessageRow? {
                    window.timeline.image?.rows.last?.message
                }
                let hold = try await proof.holdSend(server: .primary, channel: 0)
                let composer = try Composer(session: session, channelId: channel)
                composer.editText { $0.edit(to: "hello https://a.example") }
                composer.send()
                try await eventually { newest()?.sendState == .sending }
                #expect(newest()?.menu(allowed: nil) == [[.offer(.copyText)]])
                hold.release()
                try await eventually { newest().map { $0.isOwn && $0.pending == nil } ?? false }

                // The server has no such message to answer.
                composer.editText { $0.edit(to: "to nobody") }
                composer.reply(to: .init(messageId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab"))
                composer.send()
                try await eventually { newest()?.sendState == .refused }
                let again: [MessageMenuEntry] = [.offer(.retry), .offer(.copyText)]
                #expect(newest()?.menu(allowed: nil) == [again, [.offer(.discard)]])
                await composer.saveNow()
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func markdownIsTheTextAsWrittenWithThePresentNames() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            let person = try #require(
                try session.mentionSuggestions(channelId: channel, query: "").first {
                    if case .user = $0.target { true } else { false }
                })
            guard case .user(let userId) = person.target else { return }
            let written = "**bold** ||for|| @mention(<@\(userId)>)"
            try await session.withDrawnConversation(channel) { window, _ in
                let id = try #require(window.timeline.messageIds.last)
                try await proof.editMessage(server: .primary, id: id, content: written)
                try await eventually {
                    window.timeline.image?.rows.last?.message?.isEdited == true
                }
                let row = try #require(window.timeline.image?.rows.last?.message)
                #expect(row.markdown(in: session) == "**bold** ||for|| @\(person.name)")
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func markdownIsThatOfAnEditOnItsWay() async throws {
        let edit = FfiOperation(
            id: "2", channelId: "3",
            kind: .edit(target: .remote(id: "1"), content: "_new_", embeds: nil), state: .queued,
            attempts: 0, dependsOn: nil, failure: nil, messageId: nil, historyProjected: false,
            message: nil, createdAtUs: 0)
        try await withProofServer { _, session in
            #expect(row("old", pending: edit).markdown(in: session) == "_new_")
        }
    }
}

extension FfiMessageActions {
    fileprivate static func only(
        reply: Bool = false, edit: Bool = false, viewReactions: Bool = false,
        pin: FfiPinChange? = nil, delete: FfiDeleteAs? = nil
    ) -> FfiMessageActions {
        FfiMessageActions(
            reply: reply, edit: edit, react: false, viewReactions: viewReactions, pin: pin,
            delete: delete)
    }
}
