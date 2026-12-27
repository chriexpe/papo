//! What a file of the message being written can be drawn from, once the SDK has all of it: a picture's
//! bytes, a film for a player, or a sound as a file. Drawing is the app's.

public import Foundation
public import PapoFFI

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

    /// A picture that can be cut and turned: one that does not move, in a format that the SDK writes.
    /// Nil for any other file, and until the SDK has it.
    public func editablePicture(of file: DraftAttachment) async -> FfiImageInfo? {
        guard case .ready(let staged) = file.state,
            let info = try? await session.inspectImage(source: staged), !info.animated
        else { return nil }
        return info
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
