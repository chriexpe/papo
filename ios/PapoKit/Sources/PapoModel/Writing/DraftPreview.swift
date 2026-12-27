//! What a file of the message being written can be drawn from, once the SDK has all of it: a picture's
//! bytes, a film for a player, or a sound as a file; and which of its parts can be cut out. Drawing is
//! the app's.

public import Foundation
public import PapoFFI

/// What can be cut out of a file.
public enum AttachmentCutting: Sendable {
    /// Any part of a picture that does not move.
    case picture(widthPx: Int, heightPx: Int)
    /// What lies between two places of this grid.
    case sound(FfiTrimGrid)
    /// What lies between two of its places, of which not every one can be its first.
    case film(FilmCutting)
}

extension Composer {
    /// All bytes of a file that the message will show as a picture. Nil for any other, and until
    /// the SDK has the file.
    public func pictureData(of file: DraftAttachment) async -> Data? {
        guard case .ready(let staged) = file.state else { return nil }
        return switch await session.kind(of: staged, named: file.name) {
        case .image, .gif: try? await session.pictureData(staged)
        case .video, .audio, .file: nil
        }
    }

    /// Nil for a file that the SDK cannot cut, and until it has the file.
    public func cutting(of file: DraftAttachment) async -> AttachmentCutting? {
        guard case .ready(let staged) = file.state else { return nil }
        switch try? await session.inspectAttachment(source: staged) {
        case .image(let info) where info.pixelsEditable:
            return .picture(widthPx: Int(info.width), heightPx: Int(info.height))
        case .media(let info):
            if let grid = info.trimming { return .sound(grid) }
            // Its codecs have to be looked into, which takes longer.
            guard file.kindByName == .video,
                let inspection = try? await session.inspectExport(source: staged)
            else { return nil }
            return FilmCutting(
                inspection, size: file.options.size,
                roomBytes: draft.attachments.roomBytes(for: file)
            ).map(AttachmentCutting.film)
        case .image, .other, .unrecognized, nil:
            return nil
        }
    }

    /// A film from its beginning to its end. Nil for any other file, and until the SDK has it.
    public func film(of file: DraftAttachment) -> MediaReader? {
        guard case .ready(let staged) = file.state, file.kindByName == .video else { return nil }
        return MediaReader(staged, of: session)
    }

    /// A sound in a new folder in `parent`: iOS decodes only what is a file. Nil for any other, until
    /// the SDK has it, and when there is no room.
    public func soundFile(
        of file: DraftAttachment, in parent: URL
    ) async -> AttachmentFile? {
        guard case .ready(let staged) = file.state, file.kindByName == .audio else { return nil }
        let ending = NSString(string: file.name).pathExtension
        return try? await session.file(of: staged, ending: ending, in: parent)
    }
}
