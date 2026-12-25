//! A picture or video that a message shows: a file of its own, or a picture of a page whose card it
//! has. Rows, the viewer and saving treat them alike.

public import Foundation
public import PapoFFI

public enum MessageMedia: Hashable, Sendable {
    case file(FfiAttachment)
    case page(FfiCardPicture)

    public var kind: FfiAttachmentKind {
        switch self {
        case .file(let attachment): attachment.kind
        case .page(let picture): picture.kind
        }
    }

    public var size: FfiMediaSize {
        switch self {
        case .file(let attachment): attachment.mediaSize
        case .page(let picture): picture.size
        }
    }

    /// Nil where the server found none.
    public var mimeType: String? {
        switch self {
        case .file(let attachment): attachment.mimeType
        case .page(let picture): picture.mime
        }
    }

    /// The best that the server has of it. Nil for a file that it gives to nobody.
    public var original: FfiMediaSource? {
        switch self {
        case .file(let attachment): attachment.id.map(FfiMediaSource.attachment)
        case .page(let picture): picture.source
        }
    }

    /// Whether it is a GIF whose file is too large to move among the messages: all of it is in the
    /// memory meanwhile, and several can show at once. Nobody knows this of a page's picture.
    public var isTooLargeToMove: Bool {
        guard case .file(let attachment) = self, let sizeBytes = attachment.sizeBytes
        else { return false }
        return kind == .gif && sizeBytes > Self.largestMovingBytes
    }

    /// Far above what GIFs are made with to be sent.
    private static let largestMovingBytes = 20_000_000

    /// What to load to draw it in `box`, in better and better versions. The server has only one of a
    /// page's picture.
    public func pictures(in box: PictureBox, scale: CGFloat) -> [FfiMediaSource] {
        switch self {
        case .file(let attachment): attachment.pictures(in: box, scale: scale)
        case .page(let picture): [picture.source]
        }
    }
}

extension PictureCovers {
    /// The file whose cover hides it. Nil once it may be seen; a page's picture has no cover.
    public func covered(_ media: MessageMedia) -> FfiAttachment? {
        guard case .file(let attachment) = media, hide(attachment) else { return nil }
        return attachment
    }
}
