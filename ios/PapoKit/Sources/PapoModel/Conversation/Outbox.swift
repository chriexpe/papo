//! What an account still has to send, and how far the files of the message that is being sent have
//! gone up. The SDK sends one message at a time, so there is never more than one to follow.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class Outbox {
    /// Whether anything waits for its turn or is on its way.
    private(set) var hasWork = false

    private var upload: FfiUploadProgress?
    @ObservationIgnored private var operations: [FfiOperation] = []

    /// How far one file of a message is. Nil while the message waits for its turn, and once it is
    /// over.
    public subscript(file index: Int, of localId: String) -> FfiAttachmentProgress? {
        guard let upload, upload.operationId == localId,
            upload.attachments.indices.contains(index)
        else { return nil }
        return upload.attachments[index]
    }

    /// Follows it until the session closes or the task is cancelled.
    func follow(_ session: FfiSession) async throws {
        defer { show([], upload: nil) }
        let changes = try await session.outgoing().observeChanges()
        let snapshot = try changes.snapshot()
        show(snapshot.operations, upload: snapshot.uploadProgress)
        try await PapoModel.follow(changes) { update in
            var operations = self.operations
            try operations.apply(update.diffs.map(\.listEdit))
            self.show(operations, upload: update.uploadProgress)
        }
    }

    /// Changes only what is new: every row with an upload looks again otherwise.
    private func show(_ operations: [FfiOperation], upload: FfiUploadProgress?) {
        self.operations = operations
        let hasWork = operations.contains(where: \.isUnderway)
        if self.hasWork != hasWork { self.hasWork = hasWork }
        if self.upload != upload { self.upload = upload }
    }
}

extension FfiOperation {
    fileprivate var isUnderway: Bool {
        switch state {
        case .preparing, .queued, .sending: true
        case .sent, .failed, .unknown, .unsupported: false
        }
    }
}

extension FfiAttachmentProgress {
    /// From 0 to 1. That all of it left does not say that the server has it.
    public var fraction: Double {
        totalBytes == 0 ? 1 : min(1, Double(bytesUploaded) / Double(totalBytes))
    }
}
