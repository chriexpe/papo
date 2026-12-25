//! Writing in one conversation: the draft on screen, storing it, and handing it to the outbox.
//! The SDK owns the stored draft, the outbox and every retry. This owns what the field shows and
//! the messages the outbox did not take. Editing a message that was sent is in `MessageEdit.swift`.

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
        /// The held messages could not go back in front of what is written now.
        case notRestored
    }

    public let channelId: String
    public private(set) var draft = MessageDraft()
    /// What went wrong last, until the text changes.
    public private(set) var problem: Problem?
    /// Whether a message is on its way into the outbox. One goes at a time, so none overtakes.
    public private(set) var isSending = false
    /// The message being edited, which the field shows instead of the draft.
    public internal(set) var edit: MessageEdit?
    /// Messages kept out of the field, oldest first: the outbox did not take them while newer
    /// writing was there, or may have them after all.
    private(set) var held: [SentDraft] = []

    @ObservationIgnored let session: FfiSession
    @ObservationIgnored private let drafts: FfiComposer
    @ObservationIgnored private let saveDelay: Duration

    /// Goes up with every change, for the SDK to order saves and sends by.
    @ObservationIgnored private var sequence: UInt64 = 0
    /// Whether the stored draft lacks a change made here.
    @ObservationIgnored private var hasUnsavedChanges = false
    /// Whether the stored draft was read. Until then nothing may be stored over it.
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var autosave: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored var saving: Task<Void, Never>?
    @ObservationIgnored private var typingReported: ContinuousClock.Instant?

    init(session: FfiSession, channelId: String, saveDelay: Duration = .milliseconds(400)) throws {
        self.session = session
        self.channelId = channelId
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
    /// meanwhile. Does nothing once that succeeded.
    private func loadOnce() async throws {
        guard !isLoaded else { return }
        let stored = try await drafts.load()?.body.message
        let text = try stored.map { try session.decodeComposerMentions(wire: $0.content) }
        guard !isLoaded else { return }
        isLoaded = true
        guard let stored, let text, !draft.hasContent else { return }
        var restored = MessageDraft(stored, text: text)
        // What sending a stored draft leaves behind.
        guard !restored.text.text.isEmpty || restored.reply != nil else { return }
        restored.reply = draft.reply ?? restored.reply
        draft = restored
        if sequence != 0 { changed() }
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
        problem = nil
        changed()
        if isNewText, draft.hasContent { reportTyping() }
    }

    /// Answers a message, or stops answering one.
    public func reply(to reply: MessageDraft.Reply?) {
        guard draft.reply != reply else { return }
        draft.reply = reply
        changed()
    }

    // MARK: Sending

    /// Empties the field and puts the message in the outbox, which sends it once online.
    ///
    /// A message the outbox refuses comes back into the field, or is held when something else was
    /// written meanwhile. One that it may have taken is held in any case.
    public func send() {
        guard canSend else { return }
        autosave?.cancel()
        sequence += 1
        let sent = SentDraft(
            draft: draft, localId: UUID().uuidString.lowercased(), sequence: sequence)
        draft = MessageDraft()
        // Taking the message empties the stored draft in the same step.
        hasUnsavedChanges = false
        problem = nil
        isSending = true
        sending = Task {
            // Sending empties the stored draft, so this is the last moment to read it.
            try? await loadOnce()
            settle(sent, await admit(sent))
            isSending = false
        }
    }

    /// Hands `sent` to the outbox and says whether it is in there. Nil when that cannot be told
    /// now, which never allows sending it again.
    func admit(_ sent: SentDraft) async -> FfiAdmissionOutcome? {
        do {
            try await drafts.send(
                sequence: sent.sequence, localId: sent.localId, message: sent.draft.message,
                atUs: .unixMicrosecondsNow)
            return .admitted
        } catch FfiComposerError.Rejected(disposition: .notAdmitted, reason: _) {
            return .notAdmitted
        } catch {
            return try? await session.outgoing().reconcileAdmission(localId: sent.localId)
        }
    }

    /// Acts on what `admit` said of `sent`.
    func settle(_ sent: SentDraft, _ outcome: FfiAdmissionOutcome?) {
        switch outcome {
        case .admitted:
            return
        case .notAdmitted where sequence == sent.sequence:
            problem = .notQueued
            draft = sent.draft
            changed()
        case .notAdmitted:
            problem = .notQueued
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

        let before = draft
        for sent in returning.reversed() { draft.text.prepend(sent.draft.text) }
        draft.reply = before.reply ?? returning.lazy.compactMap(\.draft.reply).first
        changed()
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
        held.removeAll()
        problem = nil
    }

    /// Drops held messages that are in the outbox after all, which could not be told before, and
    /// gives those that are not. Leaves alone one that is held only since this began.
    private func dropAdmitted() async throws -> [SentDraft] {
        var returning: [SentDraft] = []
        for sent in held {
            switch try await session.outgoing().reconcileAdmission(localId: sent.localId) {
            case .admitted: held.removeAll { $0.localId == sent.localId }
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

/// A message on its way into the outbox, with what it takes to put it back into the field.
struct SentDraft: Sendable {
    let draft: MessageDraft
    /// The outbox's name for it, chosen here once and never reused.
    let localId: String
    /// The change that emptied the field.
    let sequence: UInt64
}
