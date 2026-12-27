//! Writing in one conversation: the draft on screen, storing it, and handing it to the outbox.
//! The SDK owns the stored draft, the outbox and every retry. This owns what the field shows and
//! the messages the outbox did not take. Editing a message that was sent is in `MessageEdit.swift`,
//! and sending a GIF, which leaves what is written alone, in `GifSending.swift`.

import Foundation
import Observation
import PapoFFI

/// One conversation's composer. Get it from `Composers`: it must be its draft's only writer, and it
/// outlives its screen, so that a save or a send that ends later still lands in it.
@MainActor
@Observable
public final class Composer {
    public enum Problem: Equatable, Sendable {
        /// The message did not enter the outbox. It is back in the field, or held.
        case notQueued
        /// Whether the message entered the outbox cannot be told now. It is held, never in the
        /// field, where it could be sent twice. `restoreHeld` finds out.
        case unsettled
        /// As `notQueued`, because a file cannot be sent without its metadata.
        case metadataStays
        /// As `notQueued`, because a file cannot be cut as it was asked for.
        case cutFailed
        /// The message was not sent, because its cards break a rule of the server.
        case cardsBroken
        /// The held messages could not go back in front of what is written now.
        case notRestored
    }

    public let channelId: String
    public private(set) var draft = MessageDraft()
    /// What went wrong last, until the message changes.
    public private(set) var problem: Problem?
    /// Why a file was left out last, until the message changes.
    public private(set) var attachmentProblem: AttachmentProblem?
    /// Why the last voice message is not in it, or ended early, until the message changes.
    public internal(set) var recordingProblem: RecordingProblem?
    /// Whether a message is on its way into the outbox. One goes at a time, so none overtakes.
    public private(set) var isSending = false
    /// The message being edited, which the field shows instead of the draft.
    public internal(set) var edit: MessageEdit?
    /// Messages kept out of the field, oldest first: the outbox did not take them while newer
    /// writing was there, or may have them after all.
    private(set) var held: [SentDraft] = []

    @ObservationIgnored let session: FfiSession
    @ObservationIgnored private let drafts: FfiComposer
    @ObservationIgnored private let settings: DeviceSettings
    @ObservationIgnored private let saveDelay: Duration

    /// Goes up with every change, for the SDK to order saves and sends by.
    @ObservationIgnored private var sequence: UInt64 = 0
    /// Whether the stored draft lacks a change made here.
    @ObservationIgnored private var hasUnsavedChanges = false
    /// Whether the stored draft was read. Until then nothing may be stored over it.
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isRestoring = false
    /// Why the outbox did not take the last message. One goes at a time.
    @ObservationIgnored private var refusal = Problem.notQueued
    @ObservationIgnored private var autosave: Task<Void, Never>?
    @ObservationIgnored var sending: Task<Void, Never>?
    @ObservationIgnored var saving: Task<Void, Never>?
    @ObservationIgnored private var typingReported: ContinuousClock.Instant?

    init(
        session: FfiSession, channelId: String, settings: DeviceSettings = DeviceSettings(),
        saveDelay: Duration = .milliseconds(400)
    ) throws {
        self.session = session
        self.channelId = channelId
        self.settings = settings
        self.saveDelay = saveDelay
        drafts = try session.composer(channelId: channelId)
    }

    public var canSend: Bool { !isSending && draft.hasContent }

    public var heldCount: Int { held.count }

    // MARK: Writing

    /// Shows the stored draft, unless something was written first.
    func load() async {
        // Tried again before the first save.
        try? await loadOnce()
    }

    /// Reads the stored draft into a field that has no text, keeping a reply that was chosen
    /// meanwhile. The stored files come back in any case, except for those the SDK lost, which
    /// `attachmentProblem` tells. Does nothing once that succeeded.
    private func loadOnce() async throws {
        guard !isLoaded else { return }
        let stored = try await drafts.load()?.body.message
        let text = try stored.map { try session.decodeComposerMentions(wire: $0.content) }
        guard !isLoaded else { return }
        isLoaded = true
        guard let stored, let text else { return }
        let restored = MessageDraft(stored, text: text)
        let bringsText = !restored.text.text.isEmpty || restored.reply != nil
        let bringsMore = !restored.attachments.isEmpty || !restored.cards.isEmpty
        // None of it is what sending a stored draft leaves behind.
        guard bringsMore || (bringsText && !draft.hasText) else { return }
        if !draft.hasText {
            draft.text = restored.text
            draft.reply = draft.reply ?? restored.reply
        }
        draft.attachments = restored.attachments + draft.attachments
        draft.cards = restored.cards + draft.cards
        // Its stored files have only what is to be cut.
        for file in restored.attachments { file.prepare(in: session) }
        let isWhole = !restored.attachments.contains { $0.isFailed || $0.isUndecided }
        if sequence != 0 || !isWhole { checkAttachments() }
    }

    /// Changes the text: what the field holds now, a new caret, a picked suggestion.
    public func editText(_ edit: (inout DraftText) -> Void) {
        if self.edit != nil { return editEdit(edit) }
        var text = draft.text
        edit(&text)
        let isNewText = !text.text.utf16.elementsEqual(draft.text.text.utf16)
        let isChange = isNewText || text.mentions != draft.text.mentions
        draft.text = text
        guard isChange else { return }
        edited()
        if isNewText, draft.hasText { reportTyping() }
    }

    /// Answers a message, or stops answering one.
    public func reply(to reply: MessageDraft.Reply?) {
        guard draft.reply != reply else { return }
        draft.reply = reply
        changed()
    }

    /// Puts `cards` in the place of `before`, which the message had when the person began to change them.
    /// One that came back into the message since stays, in front of them.
    public func write(_ cards: [WrittenCard], insteadOf before: [WrittenCard]) {
        let known = Set(before.map(\.id))
        let all = draft.cards.filter { !known.contains($0.id) } + cards
        guard draft.cards != all else { return }
        draft.cards = all
        edited()
    }

    // MARK: Files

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
        draft.attachments.append(file)
        attachmentProblem = nil
        edited()
        file.copy(in: session, load: load) { file in
            // One that is sent or held is no part of what is written now.
            guard self.draft.attachments.contains(where: { $0 === file }) else { return }
            self.checkAttachments()
        }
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
    /// fetched, and stores the others.
    private func checkAttachments() {
        let (files, problem) = draft.attachments.fitting()
        for file in draft.attachments where !files.contains(where: { $0 === file }) {
            file.cancel()
        }
        draft.attachments = files
        attachmentProblem = problem?.added(to: attachmentProblem) ?? attachmentProblem
        for file in files where file.isUndecided { Task { await decideMetadata(of: file) } }
        changed()
    }

    // MARK: Sending

    /// Empties the field and puts the message in the outbox, which sends it once online.
    ///
    /// A message the outbox refuses comes back into the field, or is held when something else was
    /// written meanwhile. One that it may have taken is held in any case.
    public func send() {
        guard canSend else { return }
        guard !draft.attachments.contains(where: { $0.preparation == .failed }) else {
            problem = .cutFailed
            return
        }
        guard cardIssues.isEmpty else {
            problem = .cardsBroken
            return
        }
        autosave?.cancel()
        sequence += 1
        let sent = SentDraft(
            draft: draft, localId: UUID().uuidString.lowercased(), sequence: sequence)
        draft = MessageDraft()
        // Taking the message empties the stored draft in the same step.
        hasUnsavedChanges = false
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
            settle(sent, await admit(sent))
            isSending = false
        }
    }

    /// Hands `sent` to the outbox and says whether it is in there. Nil when that cannot be told
    /// now, which never allows sending it again.
    func admit(_ sent: SentDraft) async -> FfiAdmissionOutcome? {
        refusal = .notQueued
        // The outbox could not give the message back.
        for file in sent.draft.attachments where !(await file.isCutOut()) {
            refusal = .cutFailed
            return .notAdmitted
        }
        // One of its files will not come, so the outbox never hears of the message.
        guard let message = try? sent.draft.message(in: session) else { return .notAdmitted }
        do {
            try await drafts.send(
                sequence: sent.sequence, localId: sent.localId, message: message,
                atUs: .unixMicrosecondsNow)
            return .admitted
        } catch FfiComposerError.Rejected(disposition: .notAdmitted, reason: _) {
            return .notAdmitted
        } catch {
            if case FfiComposerError.Rejected(_, let reason) = error, reason.isAboutChanges {
                let isCut = sent.draft.attachments.contains { $0.options.isCut }
                refusal = isCut ? .cutFailed : .metadataStays
            }
            return try? await session.outgoing().reconcileAdmission(localId: sent.localId)
        }
    }

    /// Acts on what `admit` said of `sent`.
    func settle(_ sent: SentDraft, _ outcome: FfiAdmissionOutcome?) {
        switch outcome {
        case .admitted:
            sent.leaveToOutbox()
        case .notAdmitted where sequence == sent.sequence:
            problem = refusal
            draft = sent.draft
            checkAttachments()
        case .notAdmitted:
            problem = refusal
            held.append(sent)
        case nil:
            problem = .unsettled
            held.append(sent)
        }
    }

    // MARK: Held messages

    /// Puts the held messages in front of what is written now, if the SDK can store it all
    /// together. Otherwise everything stays as it was.
    public func restoreHeld() async {
        guard !isRestoring, !held.isEmpty else { return }
        isRestoring = true
        defer { isRestoring = false }
        let returning: [SentDraft]
        do {
            returning = try await dropAdmitted()
        } catch {
            problem = .notRestored
            return
        }
        // Another send may have gone wrong meanwhile.
        if held.count == returning.count { problem = nil }
        guard !returning.isEmpty else { return }
        let files = returning.flatMap(\.draft.attachments) + draft.attachments
        // The SDK cannot tell: a stored draft leaves out what is still being copied.
        let cards = returning.flatMap(\.draft.cards) + draft.cards
        guard files.fitOneMessage, cards.count <= [WrittenCard].most else {
            problem = .notRestored
            return
        }

        let before = draft
        for sent in returning.reversed() { draft.text.prepend(sent.draft.text) }
        draft.reply = before.reply ?? returning.lazy.compactMap(\.draft.reply).first
        draft.attachments = files
        draft.cards = cards
        checkAttachments()
        autosave?.cancel()
        let restored = sequence
        do {
            try await store()
        } catch  where sequence == restored {
            draft = before
            changed()
            problem = .notRestored
            return
        } catch {
            // Written in since: it all stays in the field, and the next save tries again.
        }
        let ids = Set(returning.map(\.localId))
        held.removeAll { ids.contains($0.localId) }
    }

    /// Forgets the held messages.
    public func discardHeld() {
        guard !isRestoring, !held.isEmpty else { return }
        // It may have one of them after all.
        for sent in held { sent.leaveToOutbox() }
        held.removeAll()
        problem = nil
    }

    /// Drops held messages that are in the outbox after all, which could not be told before, and
    /// gives those that are not. Leaves alone one that is held only since this began.
    private func dropAdmitted() async throws -> [SentDraft] {
        var returning: [SentDraft] = []
        for sent in held {
            switch try await session.outgoing().reconcileAdmission(localId: sent.localId) {
            case .admitted:
                sent.leaveToOutbox()
                held.removeAll { $0.localId == sent.localId }
            case .notAdmitted: returning.append(sent)
            }
        }
        return returning
    }

    // MARK: Storing

    /// Stores what is not stored yet, without waiting for a pause in the writing. Call it when the
    /// screen or the app goes away.
    public func saveNow() async {
        await sending?.value
        await saving?.value
        autosave?.cancel()
        if hasUnsavedChanges { try? await store() }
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
        file.prepare(in: session)
        changed()
    }

    /// The person changed the message, so what went wrong with sending it is no longer about it.
    func edited() {
        problem = nil
        recordingProblem = nil
        changed()
    }

    /// Stores the draft once the writing pauses. A save the SDK refuses is tried again after the
    /// next change, and by `saveNow`.
    private func changed() {
        sequence += 1
        hasUnsavedChanges = true
        autosave?.cancel()
        autosave = Task {
            guard (try? await Task.sleep(for: saveDelay)) != nil else { return }
            try? await store()
        }
    }

    private func store() async throws {
        try await loadOnce()
        do {
            try await storeOnce()
        } catch FfiOutgoingError.StaleDraft {
            // Something else stored a draft. Reading it is what allows writing over it.
            _ = try await drafts.load()
            try await storeOnce()
        }
    }

    private func storeOnce() async throws {
        let stored = sequence
        try await drafts.save(
            sequence: stored, body: draft.stored, atUs: .unixMicrosecondsNow)
        if stored == sequence { hasUnsavedChanges = false }
    }

    /// Others see typing for ten seconds after a report, so one every five keeps it steady.
    private func reportTyping() {
        let now = ContinuousClock.now
        if let typingReported, now - typingReported < .seconds(5) { return }
        typingReported = now
        // Refused while offline, when nobody could see it.
        try? session.reportTyping(channelId: channelId)
    }
}
