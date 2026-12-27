//! Writing in one conversation: the draft on screen, storing it, and handing it to the outbox.
//! The SDK owns the stored draft, the outbox and every retry. This owns what the field shows and
//! the messages the outbox did not take. Sending is in `ComposerSending.swift`, the files are in
//! `ComposerAttachments.swift`, editing a message that was sent is in `MessageEdit.swift`, and
//! sending a GIF, which leaves what is written alone, in `GifSending.swift`.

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
        /// As `notQueued`, because a file cannot be changed as it was asked for.
        case cutFailed
        /// The message was not sent, because a film in it is too large as it is.
        case oversized
        /// The message was not sent, because its files are too large together.
        case tooLargeTogether
        /// The message was not sent, because its cards break a rule of the server.
        case cardsBroken
        /// The held messages could not go back in front of what is written now.
        case notRestored
    }

    public let channelId: String
    public internal(set) var draft = MessageDraft()
    /// What went wrong last, until the message changes.
    public internal(set) var problem: Problem?
    /// Why a file was left out last, until the message changes.
    public internal(set) var attachmentProblem: AttachmentProblem?
    /// Why the last voice message is not in it, or ended early, until the message changes.
    public internal(set) var recordingProblem: RecordingProblem?
    /// Whether a message is on its way into the outbox. One goes at a time, so none overtakes.
    public internal(set) var isSending = false
    /// The message on its way until it is handed to the outbox. It can wait minutes for its files, so it is
    /// stored in front of what is written meanwhile.
    var awaited: SentDraft?
    /// The message being edited, which the field shows instead of the draft.
    public internal(set) var edit: MessageEdit?
    /// Messages kept out of the field, oldest first: the outbox did not take them while newer
    /// writing was there, or may have them after all.
    var held: [SentDraft] = []

    @ObservationIgnored let session: FfiSession
    @ObservationIgnored let drafts: FfiComposer
    @ObservationIgnored let settings: DeviceSettings
    @ObservationIgnored let attendance: AppAttendance
    @ObservationIgnored private let saveDelay: Duration

    /// Goes up with every change, for the SDK to order saves and sends by.
    @ObservationIgnored var sequence: UInt64 = 0
    /// Whether the stored draft lacks a change made here.
    @ObservationIgnored var hasUnsavedChanges = false
    /// Whether the stored draft was read. Until then nothing may be stored over it.
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isRestoring = false
    /// Why the outbox did not take the last message. One goes at a time.
    @ObservationIgnored var refusal = Problem.notQueued
    @ObservationIgnored var autosave: Task<Void, Never>?
    @ObservationIgnored var sending: Task<Void, Never>?
    @ObservationIgnored var saving: Task<Void, Never>?
    @ObservationIgnored private var typingReported: ContinuousClock.Instant?

    init(
        session: FfiSession, channelId: String, settings: DeviceSettings = DeviceSettings(),
        attendance: AppAttendance = AppAttendance(), saveDelay: Duration = .milliseconds(400)
    ) throws {
        self.session = session
        self.channelId = channelId
        self.settings = settings
        self.attendance = attendance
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
    func loadOnce() async throws {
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
        for file in restored.attachments {
            file.prepare(in: session, attendance: attendance)
        }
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
        // The SDK cannot tell: a stored draft leaves out what is still being copied.
        guard let whole = draft.following(returning.map(\.draft)) else {
            problem = .notRestored
            return
        }

        let before = draft
        draft = whole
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
        // One that waited for its files can still be stored in front of what is written.
        changed()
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
        // Files can take minutes, and longer when the app is left meanwhile.
        if !awaitsFiles { await sending?.value }
        await saving?.value
        autosave?.cancel()
        if hasUnsavedChanges { try? await store() }
    }

    /// The person changed the message, so what went wrong with sending it is no longer about it.
    func edited() {
        problem = nil
        recordingProblem = nil
        changed()
    }

    /// Stores the draft once the writing pauses. A save the SDK refuses is tried again after the
    /// next change, and by `saveNow`.
    func changed() {
        sequence += 1
        hasUnsavedChanges = true
        autosave?.cancel()
        autosave = Task {
            guard (try? await Task.sleep(for: saveDelay)) != nil else { return }
            try? await store()
        }
    }

    func store() async throws {
        try await loadOnce()
        do {
            try await storeOnce()
        } catch FfiOutgoingError.StaleDraft {
            // Something else stored a draft. Reading it is what allows writing over it.
            _ = try await drafts.load()
            try await storeOnce()
        }
    }

    /// What is written, after a message that no outbox has yet. If one draft cannot hold both, it is the
    /// message.
    private var draftToStore: MessageDraft {
        guard let awaited else { return draft }
        return draft.following([awaited.draft]) ?? awaited.draft
    }

    private func storeOnce() async throws {
        let stored = sequence
        try await drafts.save(
            sequence: stored, body: draftToStore.stored, atUs: .unixMicrosecondsNow)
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
