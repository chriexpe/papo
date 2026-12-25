//! What a file that the SDK holds for sending will be shown as, how large, and the bytes to draw it
//! from. Decoding is the app's.

public import Foundation
public import PapoFFI

extension FfiSession {
    /// What the message will show the file as once it was sent.
    public func kind(
        of file: FfiStagedAttachment, named name: String
    ) async -> FfiAttachmentKind {
        await showing(file, named: name).kind
    }

    /// As `kind`, with the size of a picture or a video.
    func showing(
        _ file: FfiStagedAttachment, named name: String
    ) async -> (kind: FfiAttachmentKind, size: FfiMediaSize) {
        // The server looks into a file to tell what it is. Here only pictures need that: films and
        // sounds go by their names.
        let picture = try? await inspectImage(source: file)
        let kind = attachmentKind(
            mime: picture?.format.mimeType ?? "", fileName: name, sizeBytes: try? file.sizeBytes())
        if let picture {
            return (kind, .exact(widthPx: picture.width, heightPx: picture.height))
        }
        return (kind, kind == .video ? await videoSize(of: file) : .unknown)
    }

    private func videoSize(of file: FfiStagedAttachment) async -> FfiMediaSize {
        guard let length = try? file.sizeBytes(), let reader = try? await openStaged(source: file)
        else { return .unknown }
        let size = try? await runBlocking {
            defer { reader.release() }
            return try PapoModel.videoSize(lengthBytes: length) { offset, count in
                try reader.read(offsetBytes: offset, lengthBytes: count)
            }
        }
        return size ?? .unknown
    }

    /// All of the file's bytes. Ask only for a picture's: a film can have 100 MB.
    public func pictureData(_ file: FfiStagedAttachment) async throws -> Data {
        let length = try file.sizeBytes()
        let reader = try await openStaged(source: file)
        return try await runBlocking {
            defer { reader.release() }
            return try wholeData(lengthBytes: length) { offset, count in
                try reader.read(offsetBytes: offset, lengthBytes: count)
            }
        }
    }
}

extension FfiImageFormat {
    fileprivate var mimeType: String? {
        switch self {
        case .jpeg: "image/jpeg"
        case .png: "image/png"
        case .gif: "image/gif"
        case .webp: "image/webp"
        case .unrecognized: nil
        }
    }
}
