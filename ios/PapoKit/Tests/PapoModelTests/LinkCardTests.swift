import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct LinkCardTests {
    private func withParts(
        of kind: FfiProofLinkCard, pictures: Int = 1,
        body: @MainActor (LinkCard) throws -> Void
    ) async throws {
        let pictures = (0..<pictures).map { FfiProofPicture.test("\($0).png") }
        try await withCard(kind, pictures: pictures) { _, row in
            // The card stands for the link, which was all that the message said.
            #expect(row.text[.inCard].blocks.isEmpty)
            try body(#require(row.previews.first?.card))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPostGoesByItsAuthorAndShowsAllItsPictures() async throws {
        try await withParts(of: .post, pictures: 5) { card in
            #expect(card.parts == [.head, .text, .more, .media, .published, .address])
            guard case .author(let author) = card.head, case .album = card.media else {
                Issue.record("an author and an album were expected")
                return
            }
            #expect(author.name == "Harbour Notes" && author.handle == "@harbour_notes")
            #expect(author.picture != nil && card.site.icon != nil && card.site.name == "X")
            #expect(card.pictures.count == 5 && card.title == nil && card.textLines == 8)
            #expect(card.spokenTitle == "Harbour Notes (@harbour_notes)")
            #expect(card.address?.host == "x.com")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aQuotedPostStandsInItsOwnPart() async throws {
        try await withParts(of: .quotingPost, pictures: 0) { card in
            #expect(card.parts == [.head, .text, .more, .quote, .published, .address])
            #expect(card.quote?.author == "Tide Office" && card.quote?.handle == "@tide_office")
            #expect(!card.hasMore(cutText: false, cutQuote: false, cutFields: false))
            #expect(card.hasMore(cutText: false, cutQuote: true, cutFields: false))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCommunitysPostShowsOneOfItsPictures() async throws {
        try await withParts(of: .communityPost, pictures: 3) { card in
            #expect(card.head == .community("r/smallharbours", author: "lanternkeeper"))
            #expect(
                card.parts == [.head, .title, .text, .more, .media, .published, .address])
            guard case .picture = card.media else {
                Issue.record("one picture was expected")
                return
            }
            #expect(card.pictures.count == 3)
            // The others are to be seen behind "Read more".
            #expect(card.hasMore(cutText: false, cutQuote: false, cutFields: false))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aProvidersVideoIsUnderItsPictureInThePlayersShape() async throws {
        try await withParts(of: .video) { card in
            #expect(card.head == .onPicture && card.byline == "Canal Channel")
            #expect(
                card.parts == [.media, .title, .byline, .text, .more, .address])
            guard case .video(let poster) = card.media else {
                Issue.record("a video was expected")
                return
            }
            #expect(poster.lengthSeconds == 754 && poster.picture != nil)
            #expect(poster.size == .shape(widthPx: 1600, heightPx: 900))
            #expect(poster.player?.snapshot().kind == .video)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aTrackIsOneBarWithoutMoreToRead() async throws {
        try await withParts(of: .track) { card in
            #expect(card.parts == [.media, .head, .address] && card.site.name == "Spotify")
            guard case .track(let track) = card.media else {
                Issue.record("a track was expected")
                return
            }
            #expect(track.title == "Low Tide" && track.artist == "The Breakwaters")
            #expect(track.lengthSeconds == 203 && track.cover != nil)
            #expect(track.player?.snapshot().kind == .audio)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anArticleSaysHowLongReadingTakes() async throws {
        try await withParts(of: .article) { card in
            #expect(card.head == .article(minutes: 6) && card.textLines == 3)
            #expect(card.parts == [.head, .title, .text, .more, .media, .address])
            // It is shown nowhere on the card.
            #expect(card.publishedAt == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anyOtherPageShowsItsValuesAndItsFooter() async throws {
        try await withParts(of: .page, pictures: 0) { card in
            #expect(card.parts == [.head, .title, .text, .more, .fields, .footer, .address])
            #expect(card.fields.map(\.label) == ["Built", "Length", "Home port", "State"])
            #expect(card.colour != nil && card.media == nil && card.footer == "Entry 4711")
            #expect(!card.hasMore(cutText: false, cutQuote: false, cutFields: false))
            #expect(card.hasMore(cutText: false, cutQuote: false, cutFields: true))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyATallPictureStandsInATile() async throws {
        let tall = FfiProofPicture.test("tall.png", width: 900, height: 1600)
        try await withCard(.clip, pictures: [tall]) { _, row in
            // The video is wide, whatever its picture is.
            #expect(row.previews.first?.card?.hasTile == false)
        }
        try await withCard(.post, pictures: [tall]) { _, row in
            let card = try #require(row.previews.first?.card)
            #expect(card.hasTile)
            #expect(card.tile(within: 150)?.width == 150)
            let largest = try #require(card.tile(within: 1000))
            #expect(largest.width <= 180 && largest.height <= 320)
        }
        // Side by side they are no tile.
        try await withCard(.post, pictures: [tall, tall]) { _, row in
            #expect(row.previews.first?.card?.hasTile == false)
        }
    }

    // MARK: - Reading all of it

    @Test(.timeLimit(.minutes(1)))
    func everyPictureOfAPostIsThereToRead() async throws {
        try await withParts(of: .post, pictures: 6) { card in
            #expect(card.pictures.count == 6)
            #expect(card.pictureGroups == [0..<4, 4..<6])
        }
        try await withParts(of: .article) { card in #expect(card.pictures.count == 1) }
        // Its picture only announces the video.
        try await withParts(of: .video) { card in #expect(card.pictureGroups.isEmpty) }
    }

    @Test func addressesInAPagesWordsAreLinks() {
        let words = LinkCard.linked("Olá 👋 https://a.example/log, and nothing else")
        let links = words.runs.compactMap(\.link)
        #expect(links == [URL(string: "https://a.example/log")])
        #expect(String(words.characters) == "Olá 👋 https://a.example/log, and nothing else")
        #expect(LinkCard.linked("nothing").runs.allSatisfy { $0.link == nil })
    }

    @Test(.timeLimit(.minutes(1)))
    func theMenuOfALinkLeadsToItsCardOnlyWhereThatOneIsCut() async throws {
        try await withCard(.post) { _, row in
            let card = try #require(row.previews.first)
            func link(_ cutCards: Set<LinkPreview.ID>) throws -> MessageLink {
                let entries = row.menu(allowed: nil, cutCards: cutCards).joined()
                return try #require(
                    entries.compactMap { if case .link(let link) = $0 { link } else { nil } }.first)
            }
            #expect(try link([]).offers.count == 2)
            #expect(try link([card.id]).offers.first == .readCard(card.id))
        }
    }
}
