//! A message between the field and the outbox. `Composer` hands it over, or takes it back.

/// A message on its way into the outbox, with what it takes to put it back into the field.
struct SentDraft: Sendable {
    let draft: MessageDraft
    /// The outbox's name for it, chosen here once and never reused.
    let localId: String
    /// The change that emptied the field.
    let sequence: UInt64

    /// For a message that does not come back into the field.
    @MainActor
    func leaveToOutbox() {
        for file in draft.attachments { file.leaveToOutbox() }
    }
}
