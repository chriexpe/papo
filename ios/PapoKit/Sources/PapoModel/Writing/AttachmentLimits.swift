//! What one message can carry. The numbers are the SDK's, which refuses a whole message that goes
//! beyond them, so files that do not fit are left out before.

import PapoFFI

/// Why a file is not in the message.
public enum AttachmentProblem: Error, Equatable, Sendable {
    /// The message has as many files as it can carry.
    case tooMany
    /// Over `attachmentLimitBytes`.
    case tooLarge(name: String)
    /// Each file is small enough, but not all of them in one message.
    case tooLargeTogether
    case unreadable(name: String)
    /// The SDK could not keep a copy: files that wait to be sent fill the room it gives them, or
    /// the device has none left.
    case noRoom
}

extension [DraftAttachment] {
    /// The files that can go in one message, in order, and why the first of the others cannot.
    @MainActor
    func fitting() -> (files: [DraftAttachment], problem: AttachmentProblem?) {
        var files: [DraftAttachment] = []
        var heldBytes: UInt64 = 0
        var problems: [AttachmentProblem] = []
        for file in self {
            // Not known yet for a file that is still being fetched. It is looked at again then.
            let size = file.sizeBytes ?? 0
            if case .failed(let problem) = file.state {
                problem.map { problems.append($0) }
            } else if files.count >= messageAttachmentLimit() {
                problems.append(.tooMany)
            } else if size > attachmentRoomBytes(heldBytes: heldBytes) {
                problems.append(.tooLargeTogether)
            } else {
                files.append(file)
                heldBytes += size
            }
        }
        return (files, problems.first)
    }

    /// Whether one message can take them all, apart from those that will not come.
    @MainActor
    var fitOneMessage: Bool {
        let coming = filter { if case .failed = $0.state { false } else { true } }
        return coming.fitting().files.count == coming.count
    }
}
