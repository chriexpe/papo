//! What one message can carry. The numbers are the SDK's, which refuses a whole message that goes
//! beyond them, so files that do not fit are left out before.

import PapoFFI

/// Why a file is not in the message.
public enum AttachmentProblem: Error, Equatable, Sendable {
    /// The message has as many files as it can carry.
    case tooMany
    /// Over `attachmentLimitBytes`.
    case tooLarge(name: String)
    /// Over `editableVideoLimitBytes`, so that it cannot be made smaller either.
    case tooLargeToEdit(name: String)
    /// Each file is small enough, but not all of them in one message.
    case tooLargeTogether
    case unreadable(name: String)
    /// More than one file is too large or unreadable.
    case several(count: Int)
    /// The SDK could not keep a copy: files that wait to be sent fill the room it gives them, or
    /// the device has none left.
    case noRoom
}

extension AttachmentProblem {
    /// What to say when this comes on top of `earlier`, which the person may not have read yet.
    func added(to earlier: AttachmentProblem?) -> AttachmentProblem {
        guard let files, let earlierFiles = earlier?.files else { return self }
        return .several(count: earlierFiles + files)
    }

    /// How many files it names. Nil when it is about all of them together.
    private var files: Int? {
        switch self {
        case .tooLarge, .tooLargeToEdit, .unreadable: 1
        case .several(let count): count
        case .tooMany, .tooLargeTogether, .noRoom: nil
        }
    }
}

extension [DraftAttachment] {
    /// The files that can go in one message, in order, and why the others cannot.
    @MainActor
    func fitting(keepsExcess: Bool = false) -> (
        files: [DraftAttachment], problem: AttachmentProblem?
    ) {
        var files: [DraftAttachment] = []
        var heldBytes: UInt64 = 0
        var problem: AttachmentProblem?
        for file in self {
            // Nothing yet of a file that is still being fetched. It is looked at again then.
            let size = file.countedBytes
            if case .failed(let failure) = file.state {
                problem = failure?.added(to: problem) ?? problem
            } else if keepsExcess {
                files.append(file)
            } else if files.count >= messageAttachmentLimit() {
                problem = .tooMany
            } else if size > attachmentRoomBytes(heldBytes: heldBytes) {
                problem = .tooLargeTogether
            } else {
                files.append(file)
                heldBytes += size
            }
        }
        return (files, problem)
    }

    /// What a message with these files has left for one of them, or for one more.
    @MainActor
    func roomBytes(for file: DraftAttachment?) -> UInt64 {
        let others = filter { $0 !== file }
        return attachmentRoomBytes(heldBytes: others.reduce(0) { $0 + $1.countedBytes })
    }

    /// Whether one message can take them all, apart from those that will not come.
    @MainActor
    var fitOneMessage: Bool {
        let coming = filter { !$0.isFailed }
        return coming.fitting().files.count == coming.count
    }
}
