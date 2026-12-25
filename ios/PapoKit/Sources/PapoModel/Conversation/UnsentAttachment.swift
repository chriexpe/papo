//! The files of a message that the server does not have yet, for its row. They are looked into
//! before the row is shown, so that a picture has its final size from the start.

public import Foundation
public import PapoFFI

public struct UnsentAttachment: Equatable, Sendable {
    public let name: String
    /// A picture is a file until the SDK has all of it: only then can it be drawn.
    public let kind: FfiAttachmentKind
    /// A picture's, upright, or a video's, as the server will say it. Unknown for any other file.
    public let size: FfiMediaSize
    /// Nil until the SDK has all of it.
    public let sizeBytes: UInt64?
    /// Whether everybody will see it covered at first, the one who sent it too.
    public internal(set) var isSpoiler = false

    /// Whether it is drawn, and not named.
    public var isPicture: Bool { kind == .image || kind == .gif }

    /// Whether it is a video that can be drawn, for which the SDK needs all of it.
    public var isVideo: Bool { kind == .video && sizeBytes != nil }
}

/// Looks into the files of the messages in one window, once for each message. Its row is read again
/// whenever it moves on, and the last time can be after the server took the message, when its files
/// are gone from here.
actor UnsentFiles {
    private let session: FfiSession
    /// By the message's local ID. The files never change once the SDK has them.
    private var known: [String: [UnsentAttachment]] = [:]

    init(_ session: FfiSession) {
        self.session = session
    }

    /// The files of a message that was written here, in order. Empty for any other operation.
    func files(of operation: FfiOperation) async -> [UnsentAttachment] {
        guard case .message(let message) = operation.kind, !message.attachments.isEmpty
        else { return [] }
        if let files = known[operation.id] { return files }
        var files: [UnsentAttachment] = []
        var hasAll = true
        for (index, file) in message.attachments.enumerated() {
            var unsent: UnsentAttachment
            if let held = await session.unsentFile(index, of: operation.id) {
                unsent = await session.unsentAttachment(held, named: file.filename)
            } else {
                hasAll = false
                unsent = UnsentAttachment(named: file.filename)
            }
            unsent.isSpoiler = file.spoiler
            files.append(unsent)
        }
        if hasAll { known[operation.id] = files }
        return files
    }
}

extension UnsentAttachment {
    /// A file that the SDK does not have, of which only the name is known.
    fileprivate init(named name: String) {
        self.init(
            name: name, kind: attachmentKind(mime: "", fileName: name, sizeBytes: nil),
            size: .unknown, sizeBytes: nil)
    }
}

extension FfiSession {
    fileprivate func unsentAttachment(
        _ file: FfiStagedAttachment, named name: String
    ) async -> UnsentAttachment {
        let showing = await showing(file, named: name)
        return UnsentAttachment(
            name: name, kind: showing.kind, size: showing.size, sizeBytes: try? file.sizeBytes())
    }

    /// All bytes of a picture in a message that was written here. Nil once the server has the
    /// message, whose row then asks the server.
    public func unsentPictureData(_ index: Int, of localId: String) async -> Data? {
        guard let file = await unsentFile(index, of: localId) else { return nil }
        return try? await pictureData(file)
    }

    /// A video in a message that was written here, for a player. Nil once the server has the message.
    public func unsentVideo(_ index: Int, of localId: String) async -> MediaReader? {
        guard let file = await unsentFile(index, of: localId), let length = try? file.sizeBytes()
        else { return nil }
        return MediaReader {
            StagedBytes(file: try await self.openStaged(source: file), lengthBytes: length)
        }
    }

    /// Nil while it is still being copied, and after the message was sent.
    fileprivate func unsentFile(_ index: Int, of localId: String) async -> FfiStagedAttachment? {
        let captured = try? await outgoing().captureAttachment(
            localId: localId, index: UInt32(clamping: index))
        guard case .snapshot(let snapshot) = captured?.payload else { return nil }
        return try? snapshot.staged()
    }
}
