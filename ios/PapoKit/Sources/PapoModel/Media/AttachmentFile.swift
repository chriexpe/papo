//! An attachment as a file of its own on this device, for showing it outside Papo's own views.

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

/// Why an attachment did not become a file.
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
        let folder = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            // The SDK makes a safe file name out of what the sender called it.
            let save = try saveAttachment(
                id: id, target: .folder(folder: folder.path(percentEncoded: false), name: name))
            defer { save.release() }
            let path = try await save.finished()
            return AttachmentFile(url: URL(filePath: path), folder: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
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
