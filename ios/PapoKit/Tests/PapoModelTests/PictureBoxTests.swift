import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct PictureBoxTests {
    private func attachment(
        kind: FfiAttachmentKind = .image, moderation: FfiModeration = .clean,
        thumbnail: (width: Int64, height: Int64)? = nil
    ) -> FfiAttachment {
        FfiAttachment(
            id: "1", mimeType: nil, originalFileName: nil, sizeBytes: nil, width: nil, height: nil,
            thumbnailId: thumbnail == nil ? nil : "2", thumbnailWidth: thumbnail?.width,
            thumbnailHeight: thumbnail?.height, createdAt: nil, moderationStatus: nil,
            spoiler: nil, kind: kind, mediaSize: .shape(widthPx: 3, heightPx: 2),
            moderation: moderation, hiddenUntilRevealed: false)
    }

    @Test func aPictureFillsItsColumnUpToTheTallest() {
        let wide = PictureBox(.exact(widthPx: 3000, heightPx: 2000), columnWidth: 300)
        #expect(wide.size == CGSize(width: 300, height: 200) && wide.fit == .fill)
        let tall = PictureBox(.exact(widthPx: 1000, heightPx: 2000), columnWidth: 300)
        #expect(tall.size == CGSize(width: 180, height: 360) && tall.fit == .fill)
        let small = PictureBox(.exact(widthPx: 30, heightPx: 20), columnWidth: 300)
        #expect(small.size == wide.size)
    }

    /// The row lays the box out first and then chooses its files by the room that it got. The SDK
    /// rounds to whole points, so the two can be one apart.
    @Test func aBoxFitsItself() {
        var shapes: [FfiMediaSize] = [
            .unknown, .exact(widthPx: 1, heightPx: 9000), .exact(widthPx: 9000, heightPx: 1),
        ]
        for width in stride(from: UInt32(1), to: 40, by: 3) {
            for height in stride(from: UInt32(1), to: 40, by: 4) {
                shapes.append(.shape(widthPx: width, heightPx: height))
            }
        }
        for size in shapes {
            for column in [150, 251.5, 305, 333.4, 700] {
                let box = PictureBox(size, columnWidth: column)
                let again = PictureBox(size, columnWidth: box.size.width)
                #expect(abs(again.size.width - box.size.width) <= 1)
                #expect(abs(again.size.height - box.size.height) <= 1)
                #expect(again.fit == box.fit)
            }
        }
    }

    @Test func aPictureOfUnknownSizeGetsFourByThree() {
        let box = PictureBox(.unknown, columnWidth: 300)
        #expect(box.size == CGSize(width: 300, height: 225) && box.fit == .letterbox)
    }

    @Test(arguments: [(1, 9000), (9000, 1)] as [(UInt32, UInt32)])
    func anExtremeShapeLeavesRoomForWords(width: UInt32, height: UInt32) {
        let box = PictureBox(.exact(widthPx: width, heightPx: height), columnWidth: 300)
        #expect(box.size.width >= 132 && box.size.width <= 300)
        #expect(box.size.height >= 56 && box.size.height <= 360)
        #expect(box.fit == .letterbox)
    }

    /// The cell of an album cuts off the sides of a wide picture, and what is left must be sharp.
    @Test func aPictureIsDecodedLargerWhereItsRoomCutsItOff() {
        let wide = FfiMediaSize.exact(widthPx: 3000, heightPx: 1000)
        let cell = PictureBox(size: CGSize(width: 100, height: 100), fit: .fill)
        #expect(cell.longerSide(of: wide, scale: 3) == 900)
        let whole = PictureBox(size: CGSize(width: 100, height: 100), fit: .letterbox)
        #expect(whole.longerSide(of: wide, scale: 3) == 300)
        #expect(cell.longerSide(of: .unknown, scale: 3) >= 300)
    }

    /// A layout asks for the least and the most that a view can take.
    @Test func aColumnOfNoWidthOrNoEndHasABoxToo() {
        let shape = FfiMediaSize.shape(widthPx: 4, heightPx: 3)
        #expect(PictureBox(shape, columnWidth: 0).size == CGSize(width: 1, height: 56))
        #expect(PictureBox(shape, columnWidth: .infinity).size == CGSize(width: 480, height: 360))
    }

    @Test func theOriginalIsLoadedOnlyWhereTheSmallCopyWouldBlur() {
        let box = PictureBox(.shape(widthPx: 3, heightPx: 2), columnWidth: 300)
        let small = FfiMediaSource.thumbnail(id: "1")
        let original = FfiMediaSource.attachment(id: "1")
        #expect(attachment(thumbnail: (960, 640)).pictures(in: box, scale: 3) == [small])
        #expect(attachment(thumbnail: (384, 256)).pictures(in: box, scale: 3) == [small, original])
        #expect(attachment().pictures(in: box, scale: 3) == [original])
    }

    @Test func whatTheServerBlockedIsNeverShown() {
        #expect(attachment().showing == .picture)
        #expect(attachment(kind: .gif).showing == .picture)
        #expect(attachment(kind: .video).showing == .video)
        #expect(attachment(kind: .audio).showing == .sound)
        #expect(attachment(kind: .file).showing == .file)
        #expect(attachment(moderation: .blocked).showing == .blocked)
        #expect(attachment(moderation: .pending).showing == .picture)
    }
}
