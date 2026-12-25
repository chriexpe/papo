//! What an account still has to send, and how far the files of the message that is being sent have
//! gone up. The SDK sends one message at a time, so there is never more than one to follow.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class Outbox {
    /// Whether anything is on its way or will go by itself once it is its turn.
    private(set) var hasWork = false

    private var upload: FfiUploadProgress?
    /// The SDK's number of what is shown here.
    @ObservationIgnored private var version: UInt64 = 0

    /// How far one file of a message is. Nil while the message waits for its turn, and once it is
    /// over.
    public subscript(file index: Int, of localId: String) -> FfiAttachmentProgress? {
        guard let upload, upload.operationId == localId,
            upload.attachments.indices.contains(index)
        else { return nil }
        return upload.attachments[index]
    }

    /// As above for several files of a message together, where one mark stands for all of them.
    public subscript(files indices: [Int], of localId: String) -> FfiAttachmentProgress? {
        let files = indices.compactMap { self[file: $0, of: localId] }
        guard !files.isEmpty else { return nil }
        return FfiAttachmentProgress(
            bytesUploaded: files.reduce(0) { $0 + $1.bytesUploaded },
            totalBytes: files.reduce(0) { $0 + $1.totalBytes })
    }

    /// Follows it until the session closes or the task is cancelled.
    func follow(_ session: FfiSession) async throws {
        defer {
            hasWork = false
            upload = nil
            version = 0
        }
        let changes = try await session.outgoing().observeChanges()
        let snapshot = try changes.snapshot()
        show(snapshot)
        var operations = snapshot.operations
        try await PapoModel.follow(changes) { update in
            try operations.apply(update.diffs.map(\.listEdit))
            self.show(operations, upload: update.uploadProgress, version: update.version)
        }
    }

    /// Learns of a message that the SDK took just now. Following tells of it a moment later.
    func catchUp(with session: FfiSession) async throws {
        show(try await session.outgoing().observeChanges().snapshot())
    }

    private func show(_ snapshot: FfiOutgoingSnapshot) {
        show(snapshot.operations, upload: snapshot.uploadProgress, version: snapshot.version)
    }

    /// Changes only what is new: every row with an upload looks again otherwise.
    private func show(_ operations: [FfiOperation], upload: FfiUploadProgress?, version: UInt64) {
        // One of the two ways to learn of it can be behind the other.
        guard version >= self.version else { return }
        self.version = version
        let hasWork = operations.holdWork
        if self.hasWork != hasWork { self.hasWork = hasWork }
        if self.upload != upload { self.upload = upload }
    }
}

extension [FfiOperation] {
    /// The SDK keeps the order within a channel: what is queued after a message that did not go
    /// waits until the person decides about that one, however long the app runs. An outdated change
    /// asks for no decision: `dropOutdatedChanges` is about to forget it, and the rest goes then.
    fileprivate var holdWork: Bool {
        let outdated = Set(outdatedChanges.map(\.id))
        var heldUp: Set<String> = []
        for operation in self where !outdated.contains(operation.id) {
            switch operation.state {
            case .preparing, .sending:
                return true
            case .queued:
                if !heldUp.contains(operation.channelId) { return true }
            case .failed, .unknown, .unsupported:
                // The SDK passes over a reaction that did not go.
                if case .reaction = operation.kind { continue }
                heldUp.insert(operation.channelId)
            case .sent:
                continue
            }
        }
        return false
    }
}

extension FfiAttachmentProgress {
    /// From 0 to 1. That all of it left does not say that the server has it.
    public var fraction: Double {
        totalBytes == 0 ? 1 : min(1, Double(bytesUploaded) / Double(totalBytes))
    }
}
