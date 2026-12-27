//! An attachment, or a picture of a page, as a file of its own on this device, for showing it outside
//! Papo's own views.

public import Foundation
public import PapoFFI

/// Alone in a folder. Whoever asked for it removes it when it is no longer shown.
public struct AttachmentFile: Equatable, Sendable {
    public let url: URL
    private let folder: URL

    fileprivate init(url: URL, folder: URL) {
        self.url = url
        self.folder = folder
    }

    public func remove() { try? FileManager.default.removeItem(at: folder) }
}

/// Why something did not become a file.
public enum AttachmentFileError: Error, Equatable {
    case failed(FfiSaveFailure)
    /// The account signed out meanwhile.
    case sessionEnded
}

extension FfiSession {
    /// Downloads an attachment into a new folder in `parent`. Cancelling the task stops it. Nothing
    /// is left behind unless a file is returned.
    public func attachmentFile(
        id: String, name: String, in parent: URL
    ) async throws -> AttachmentFile {
        try await newFile(named: name, in: parent) { try saveAttachment(id: id, target: $0) }
    }

    /// As `attachmentFile`, for whatever a message shows.
    public func file(of media: MessageMedia, in parent: URL) async throws -> AttachmentFile {
        switch media {
        case .file(let attachment):
            guard let id = attachment.id else { throw AttachmentFileError.failed(.gone) }
            return try await attachmentFile(
                id: id, name: attachment.originalFileName ?? "", in: parent)
        case .page(let picture):
            return try await newFile(named: picture.fileName, in: parent) { target in
                switch picture.source {
                case .embedPicture(let page, let id):
                    try saveEmbedPicture(embed: page, picture: id, target: target)
                case .embedImage(let page, let revision):
                    try saveEmbedImage(id: page, revision: revision, target: target)
                default:
                    throw AttachmentFileError.failed(.gone)
                }
            }
        }
    }

    /// Copies a file that the SDK holds for sending into a new folder in `parent`. iOS goes by the
    /// `ending` of its name to know what it is. Nothing is left behind unless a file is returned.
    func file(
        of staged: FfiStagedAttachment, ending: String, in parent: URL
    ) async throws -> AttachmentFile {
        let length = try staged.sizeBytes()
        let reader = try await openStaged(source: staged)
        defer { reader.release() }
        return try await inNewFolder(of: parent) { folder in
            let url = folder.appending(path: "attachment.\(ending)")
            try await runBlocking {
                try Data().write(to: url)
                let copy = try FileHandle(forWritingTo: url)
                defer { try? copy.close() }
                try forEachPiece(lengthBytes: length) { offset, count in
                    let piece = try reader.read(offsetBytes: offset, lengthBytes: count)
                    try copy.write(contentsOf: piece)
                }
            }
            try Task.checkCancellation()
            return url
        }
    }

    /// `save` starts the download into the target it is given.
    private func newFile(
        named name: String, in parent: URL, _ save: (FfiSaveTarget) throws -> FfiMediaSave
    ) async throws -> AttachmentFile {
        try await inNewFolder(of: parent) { folder in
            // The SDK makes a safe file name out of what the sender called it.
            let save = try save(.folder(folder: folder.path(percentEncoded: false), name: name))
            defer { save.release() }
            return URL(filePath: try await save.finished())
        }
    }

    /// `make` puts the file into the folder and says where. When it throws, the folder goes.
    private func inNewFolder(
        of parent: URL, _ make: (URL) async throws -> URL
    ) async throws -> AttachmentFile {
        let folder = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            return AttachmentFile(url: try await make(folder), folder: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}

extension FfiCardPicture {
    /// The server tells no name. Other apps go by the ending to know what the file is.
    fileprivate var fileName: String {
        let ending = mime?.split(separator: "/").last?.prefix { $0 != "+" }
        return ending.map { "image.\($0)" } ?? "image"
    }
}

extension FfiMediaSave {
    /// The path of the whole file, once it is there. A cancelled job still ends by itself, and may
    /// write until then, so this waits for its end whatever happens.
    fileprivate func finished() async throws -> String {
        let progress = try subscribe()
        defer { progress.cancel() }
        return try await withTaskCancellationHandler {
            while let state = try await progress.next() {
                switch state {
                case .saving: continue
                case .saved(let path):
                    try Task.checkCancellation()
                    return path
                case .failed(let reason):
                    try Task.checkCancellation()
                    throw AttachmentFileError.failed(reason)
                }
            }
            throw AttachmentFileError.sessionEnded
        } onCancel: {
            cancel()
        }
    }
}
