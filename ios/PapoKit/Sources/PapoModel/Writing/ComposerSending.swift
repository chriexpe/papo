//! Handing what is written to the outbox. The outbox cannot give a message back once it has it, so a
//! message whose films are still being fetched or changed waits here, stored with the draft, and comes
//! back into the field when one of them cannot go, or when the person takes it back.

import Foundation
import PapoFFI

extension Composer {
    /// Empties the field and puts the message in the outbox, which sends it once online.
    ///
    /// A message the outbox refuses comes back into the field, or is held when something else was
    /// written meanwhile. One that it may have taken is held in any case.
    public func send() {
        guard canSend else { return }
        if let obstacle = obstacleToSending {
            problem = obstacle
            return
        }
        autosave?.cancel()
        let sent = SentDraft(draft: draft, localId: UUID().uuidString.lowercased())
        // What is not stored yet stays so: the message is stored until the outbox has it.
        awaited = sent
        draft = MessageDraft()
        problem = nil
        attachmentProblem = nil
        recordingProblem = nil
        isSending = true
        let before = sending
        sending = Task {
            // A GIF that was picked before this was written.
            await before?.value
            // Sending empties the stored draft, so this is the last moment to read it.
            try? await loadOnce()
            if awaitsFiles, hasUnsavedChanges { try? await store() }
            let obstacle = await obstacle(to: sent)
            // It is in the field again, or on its way as another message.
            guard isAwaited(sent) else { return }
            if let obstacle {
                refusal = obstacle
                settle(sent, .notAdmitted)
            } else {
                settle(sent, await admit(sent))
            }
            isSending = false
        }
    }

    /// What can be told at once.
    private var obstacleToSending: Problem? {
        let files = draft.attachments
        if files.contains(where: { $0.preparation == .failed }) { return .cutFailed }
        if files.contains(where: \.needsChange) { return .oversized }
        if !files.fitOneMessage { return .tooLargeTogether }
        return cardIssues.isEmpty ? nil : .cardsBroken
    }

    // MARK: Waiting for files

    /// Whether a sent message waits for its files, which can take minutes.
    var awaitsFiles: Bool {
        awaited?.draft.attachments.contains { $0.awaitedShare ?? 1 < 1 } == true
    }

    /// How far the files are that a sent message waits for, from 0 to 1. Nil when none does.
    public var awaitedShare: Double? {
        guard awaitsFiles, let awaited else { return nil }
        let shares = awaited.draft.attachments.compactMap(\.awaitedShare)
        return shares.reduce(0, +) / Double(shares.count)
    }

    private func isAwaited(_ sent: SentDraft) -> Bool { awaited?.localId == sent.localId }

    /// Puts the message that waits for its files in front of what is written now, where the files go on
    /// being made ready. It is held when one message cannot hold both. Does nothing once the outbox may
    /// have it.
    public func takeBack() {
        guard awaitsFiles, let sent = awaited else { return }
        awaited = nil
        isSending = false
        // The next message has no reason to wait for the files of this one.
        sending = nil
        guard let whole = draft.following([sent.draft]) else {
            held.append(sent)
            problem = .notRestored
            return changed()
        }
        draft = whole
        checkAttachments(keepsExcess: true)
        for file in draft.attachments { file.prepare(in: session, attendance: attendance) }
    }

    /// Waits for the files of `sent`, and gives what keeps the message from going. Ends early when the
    /// message is taken back.
    private func obstacle(to sent: SentDraft) async -> Problem? {
        for file in sent.draft.attachments {
            guard isAwaited(sent) else { return nil }
            let obstacle = await file.obstacle(in: session, attendance: attendance)
            if let obstacle { return obstacle }
        }
        // How large they are is known only now.
        return sent.draft.attachments.fitOneMessage ? nil : .tooLargeTogether
    }

    // MARK: Handing over

    /// Hands `sent` to the outbox and says whether it is in there. Nil when that cannot be told
    /// now, which never allows sending it again.
    func admit(_ sent: SentDraft) async -> FfiAdmissionOutcome? {
        refusal = .notQueued
        // One of its files will not come, so the outbox never hears of the message.
        guard let message = try? sent.draft.message(in: session) else { return .notAdmitted }
        return await enqueue(message, as: sent.localId) { reason in
            guard reason.isAboutChanges else { return }
            let isCut = sent.draft.attachments.contains { $0.options.isCut }
            refusal = isCut ? .cutFailed : .metadataStays
        }
    }

    /// Puts `message` into the outbox and empties the stored draft in the same step. What was written
    /// while the message waited is in there too, so that is stored again.
    private func enqueue(
        _ message: FfiOutgoingMessage, as localId: String,
        refused: (FfiOutgoingError) -> Void
    ) async -> FfiAdmissionOutcome? {
        let emptied = sequence + 1
        // What is written counts as a later change, or it could not be stored after this.
        sequence += 2
        hasUnsavedChanges = !draft.isEmpty
        awaited = nil
        do {
            try await drafts.send(
                sequence: emptied, localId: localId, message: message,
                atUs: .unixMicrosecondsNow)
            if hasUnsavedChanges { try? await store() }
            return .admitted
        } catch FfiComposerError.Rejected(disposition: .notAdmitted, reason: _) {
            return .notAdmitted
        } catch {
            if case FfiComposerError.Rejected(_, let reason) = error { refused(reason) }
            return try? await session.outgoing().reconcileAdmission(localId: localId)
        }
    }

    /// Acts on what `admit` said of `sent`.
    func settle(_ sent: SentDraft, _ outcome: FfiAdmissionOutcome?) {
        awaited = nil
        switch outcome {
        case .admitted:
            sent.leaveToOutbox()
        case .notAdmitted where draft.isEmpty:
            problem = refusal
            draft = sent.draft
            checkAttachments(keepsExcess: true)
        case .notAdmitted:
            problem = refusal
            held.append(sent)
        case nil:
            problem = .unsettled
            held.append(sent)
        }
    }
}
