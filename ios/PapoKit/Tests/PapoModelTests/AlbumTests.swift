import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct AlbumTests {
    /// Sends these pictures to an open conversation and gives the message's row.
    private func withRow(
        of pictures: [FfiProofPicture],
        body: @MainActor (FfiSession, MessageRow) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let id = try await proof.publishPictures(
                    server: .primary, channel: 0, pictures: pictures)
                @MainActor func row() -> MessageRow? {
                    state.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
                }
                try await eventually { row() != nil }
                try await body(session, #require(row()))
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func thePicturesOfAMessageMakeOneAlbumAndCanBeLoaded() async throws {
        let pictures: [FfiProofPicture] = [.test("beach.png"), .test("tower.png", width: 600)]
        try await withRow(of: pictures) { session, row in
            #expect(row.arrangement.album == [0, 1])
            #expect(row.attachments.map(\.originalFileName) == ["beach.png", "tower.png"])
            #expect(
                row.attachments.map(\.mediaSize) == [
                    .shape(widthPx: 1200, heightPx: 800), .shape(widthPx: 600, heightPx: 800),
                ])
            let id = try #require(row.attachments.last?.id)
            #expect(try await session.pictureData(.thumbnail(id: id)) == .png)
            #expect(try await session.pictureData(.attachment(id: id)) == .png)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCoveredPictureComesOffByItself() async throws {
        let pictures: [FfiProofPicture] = [
            .test("ending.png", spoiler: true), .test("twist.png", spoiler: true),
            .test("cast.gif", mimeType: "image/gif"),
        ]
        try await withRow(of: pictures) { _, row in
            let covers = PictureCovers()
            #expect(row.attachments.map(covers.hide) == [true, true, false])
            covers.lift(row.attachments[1])
            #expect(row.attachments.map(covers.hide) == [true, false, false])
            #expect(row.arrangement.album == [0, 1, 2])
        }
    }

    @Test func aSinglePictureStaysWhereItIsAmongTheFiles() {
        let arrangement = FileArrangement(arePictures: [false, true, false])
        #expect(arrangement.album.isEmpty && arrangement.others == [0, 1, 2])
        #expect(FileArrangement(arePictures: []).others.isEmpty)
    }

    /// The SDK knows a file that is still being sent by its place in the message.
    @Test func filesKeepTheirPlacesInTheMessageBesideAnAlbum() {
        let arrangement = FileArrangement(arePictures: [false, true, true, false, true])
        #expect(arrangement.album == [1, 2, 4] && arrangement.others == [0, 3])
    }

    @Test func anAlbumIsAsHighAsItsNumberOfPicturesSays() throws {
        #expect(AlbumBox(count: 0, columnWidth: 300) == nil)
        #expect(AlbumBox(count: 1, columnWidth: 300) == nil)
        let two = try #require(AlbumBox(count: 2, columnWidth: 300))
        #expect(two.size == CGSize(width: 300, height: 200) && two.cells.count == 2)
        let three = try #require(AlbumBox(count: 3, columnWidth: 300))
        #expect(three.size == CGSize(width: 300, height: 225) && three.cells.count == 3)
        #expect(three.cells[0].height == 225 && three.cells[1].height < 113)
        let endless = try #require(AlbumBox(count: 2, columnWidth: .infinity))
        #expect(endless.size == CGSize(width: 480, height: 320))
    }

    @Test(arguments: 2...10) func noCellLeavesItsAlbum(count: Int) throws {
        for column in [60, 150, 251.5, 314.3, 700] {
            let album = try #require(AlbumBox(count: count, columnWidth: column))
            let room = CGRect(x: 0, y: 0, width: album.size.width, height: album.size.height)
            for cell in album.cells {
                #expect(cell.minX >= 0 && cell.minY >= 0)
                #expect(cell.maxX <= room.maxX + 0.01 && cell.maxY <= room.maxY + 0.01)
            }
            #expect(album.cells.count + album.more == count)
        }
    }

    @Test func theLastCellLeadsToTheFirstPictureWithoutOne() throws {
        let four = try #require(AlbumBox(count: 4, columnWidth: 300))
        #expect(!four.counts(in: 3) && four.picture(tapped: 3) == 3)
        let six = try #require(AlbumBox(count: 6, columnWidth: 300))
        #expect(
            six.more == 2 && six.counts(in: 3) && six.picture(tapped: 3) == 4
                && six.picture(tapped: 2) == 2)
    }
}
