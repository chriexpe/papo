//! A file that was picked, and copying it into the SDK, which keeps a copy of its own until the
//! message was sent.

public import Foundation
import PapoFFI

/// A file as a picker or the camera handed it over.
public struct PickedFile: Sendable {
    public let name: String
    public let bytes: Data

    public init(name: String, bytes: Data) {
        self.name = name
        self.bytes = bytes
    }

    /// Takes over a file that nothing else needs, such as a copy of what a picker lends for a
    /// moment. It leaves its folder at once, so none is left behind however this ends. Its bytes
    /// are read from the disk only as they are used, so a film does not fill the memory.
    public init(name: String, takingOver url: URL) throws {
        defer { try? FileManager.default.removeItem(at: url) }
        self.init(name: name, bytes: try Data(contentsOf: url, options: .alwaysMapped))
    }

    /// Copies a file that is only lent, as a picker does for the length of one call.
    public init(copying url: URL) throws {
        let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        // Also what a copy that failed halfway left behind.
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: url, to: copy)
        try self.init(name: url.lastPathComponent, takingOver: copy)
    }
}

extension FfiAttachmentInput {
    /// Copies all of `bytes` and gives the SDK's copy. Cancelling the task ends the copying.
    func copy(_ bytes: Data) async throws -> FfiStagedAttachment {
        let pending = pending()
        return try await withTaskCancellationHandler {
            do {
                let most = Int(maxWriteBytes())
                for start in stride(from: bytes.startIndex, to: bytes.endIndex, by: most) {
                    try await write(bytes: bytes[start..<min(start + most, bytes.endIndex)])
                }
                try await finish()
            } catch {
                // The SDK stopped taking the file. It says why below.
                cancel()
            }
            return try await pending.wait()
        } onCancel: {
            cancel()
            // The SDK may have every byte and still wait for its turn to write them.
            pending.release()
        }
    }
}
