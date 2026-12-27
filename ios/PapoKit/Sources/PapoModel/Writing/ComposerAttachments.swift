//! The files of the message that is written: what comes in, what cannot go with it, and what is done to a
//! new one without being asked, as the person's settings have it.

import Foundation
import PapoFFI

extension Composer {
    /// How many more files the message can take.
    public var attachmentRoom: Int {
        max(0, Int(messageAttachmentLimit()) - draft.attachments.count)
    }

    /// Whether the message can take another file, before the person looks for one. When it cannot,
    /// `attachmentProblem` says so.
    public func beginAttaching() -> Bool {
        guard attachmentRoom > 0 else {
            attachmentProblem = .tooMany
            return false
        }
        return true
    }

    /// Puts a file into the message, which can be sent before the file is there. `load` fetches
    /// it. It is called `name` until then, also in a message that is sent earlier, so `name` must
    /// not be empty and should have the file's usual ending.
    public func attach(name: String, load: @escaping @Sendable () async throws -> PickedFile) {
        guard beginAttaching() else { return }
        let file = DraftAttachment(name: name)
        if settings.anonymizesAttachments { file.options.leaveMetadataOpen() }
        compact(file)
        draft.attachments.append(file)
        attachmentProblem = nil
        edited()
        file.copy(in: session, load: load) { file in
            // Its size is known now, and what it really is called.
            if case .copying = file.state { self.compact(file) }
            // It can be stored now, also with a message that waits for it.
            if self.isAwaited(file) { return self.changed() }
            // One that is sent or held is no part of what is written now.
            guard self.draft.attachments.contains(where: { $0 === file }) else { return }
            self.checkAttachments()
            // Once for all: the metadata is decided about first.
            if file.isUndecided { return }
            file.prepare(in: self.session, attendance: self.attendance)
        }
    }

    /// Gives a new film the size that new films are to have.
    private func compact(_ file: DraftAttachment) {
        let files = isAwaited(file) ? awaited?.draft.attachments : draft.attachments
        file.compact(
            settings.compactsVideos.level, roomBytes: (files ?? []).roomBytes(for: file))
    }

    /// Whether the message that waits for its files has it.
    private func isAwaited(_ file: DraftAttachment) -> Bool {
        awaited?.draft.attachments.contains { $0 === file } == true
    }

    /// Puts a voice message into the message, unless that is full, which `attachmentProblem` says then.
    /// It stays as it was recorded even when new files are to go without their metadata: there is none
    /// that Papo did not write, and other apps know it by its name for one that can be played.
    func attach(_ recording: FfiStagedAttachment, recordedAs name: String) -> Bool {
        guard beginAttaching() else { return false }
        let file = DraftAttachment(recording, recordedAs: name)
        draft.attachments.append(file)
        attachmentProblem = nil
        edited()
        checkAttachments()
        return draft.attachments.contains { $0 === file }
    }

    /// Takes a file out again.
    public func remove(_ file: DraftAttachment) {
        guard let index = draft.attachments.firstIndex(where: { $0 === file }) else { return }
        draft.attachments.remove(at: index)
        file.cancel()
        attachmentProblem = nil
        edited()
    }

    /// Leaves out the files that cannot go with the message, which shows only once they are
    /// fetched, and stores the others. With `keepsExcess` those that are too large together stay.
    func checkAttachments(keepsExcess: Bool = false) {
        let (files, problem) = draft.attachments.fitting(keepsExcess: keepsExcess)
        for file in draft.attachments where !files.contains(where: { $0 === file }) {
            file.cancel()
        }
        draft.attachments = files
        attachmentProblem = problem?.added(to: attachmentProblem) ?? attachmentProblem
        for file in files where file.isUndecided { Task { await decideMetadata(of: file) } }
        changed()
    }

    /// Has the metadata go out of a new file that has any, once the file is there. A picture or a film
    /// that the SDK cannot clean is marked as well: it is refused then rather than sent with
    /// everything, and its options offer to send it as it is.
    private func decideMetadata(of file: DraftAttachment) async {
        guard let has = await hasMetadata(file) else { return }
        // A message that took it meanwhile left it to the SDK.
        guard file.isUndecided, draft.attachments.contains(where: { $0 === file }) else { return }
        file.options.removeMetadata(has)
        // What was cut before has the metadata.
        file.prepare(in: session, attendance: attendance)
        changed()
    }
}
