//! The files of a message that the server does not have yet, for its row. They are looked into
//! before the row is shown, so that a picture has its final size from the start.

public import Foundation
public import PapoFFI

public struct UnsentAttachment: Equatable, Sendable {
    public let name: String
    /// A picture is a file until the SDK has all of it: only then can it be drawn.
    public let kind: FfiAttachmentKind
    /// A picture's, upright. Unknown for any other file.
    public let size: FfiMediaSize
    /// Nil until the SDK has all of it.
    public let sizeBytes: UInt64?

    /// Whether it is drawn, and not named.
    public var isPicture: Bool { kind == .image || kind == .gif }
}

extension FfiSession {
    /// The files of a message that was written here, in order. Empty for any other operation.
    func unsentAttachments(of operation: FfiOperation) async -> [UnsentAttachment] {
        guard case .message(let message) = operation.kind else { return [] }
        var files: [UnsentAttachment] = []
        for (index, file) in message.attachments.enumerated() {
            if let held = await unsentFile(index, of: operation.id) {
                let showing = await showing(held, named: file.filename)
                files.append(
                    UnsentAttachment(
                        name: file.filename, kind: showing.kind, size: showing.size,
                        sizeBytes: try? held.sizeBytes()))
            } else {
                let kind = attachmentKind(mime: "", fileName: file.filename, sizeBytes: nil)
                files.append(
                    UnsentAttachment(
                        name: file.filename, kind: kind, size: .unknown, sizeBytes: nil))
            }
        }
        return files
    }

    /// All bytes of a picture in a message that was written here. Nil once the server has the
    /// message, whose row then asks the server.
    public func unsentPictureData(_ index: Int, of localId: String) async -> Data? {
        guard let file = await unsentFile(index, of: localId) else { return nil }
        return try? await pictureData(file)
    }

    /// Nil while it is still being copied, and after the message was sent.
    private func unsentFile(_ index: Int, of localId: String) async -> FfiStagedAttachment? {
        let captured = try? await outgoing().captureAttachment(
            localId: localId, index: UInt32(clamping: index))
        guard case .snapshot(let snapshot) = captured?.payload else { return nil }
        return try? snapshot.staged()
    }
}
