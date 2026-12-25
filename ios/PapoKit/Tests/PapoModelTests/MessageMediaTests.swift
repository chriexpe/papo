import PapoFFI
import Testing

@testable import PapoModel

@Suite struct MessageMediaTests {
    @Test func aVeryLargeGifStandsStillAmongTheMessages() {
        func file(_ sizeBytes: Int64?, kind: FfiAttachmentKind = .gif) -> MessageMedia {
            .file(
                FfiAttachment(
                    id: "1", mimeType: nil, originalFileName: nil, sizeBytes: sizeBytes,
                    width: nil, height: nil, thumbnailId: nil, thumbnailWidth: nil,
                    thumbnailHeight: nil, createdAt: nil, moderationStatus: nil, spoiler: nil,
                    kind: kind, mediaSize: .unknown, moderation: .clean,
                    hiddenUntilRevealed: false))
        }
        #expect(!file(20_000_000).isTooLargeToMove)
        #expect(file(20_000_001).isTooLargeToMove)
        #expect(!file(nil).isTooLargeToMove)
        #expect(!file(20_000_001, kind: .image).isTooLargeToMove)
    }
}
