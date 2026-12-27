//! Editing a message that was sent. Its text takes the field in place of the draft, which stays as
//! it was, is stored as ever, and is back in the field when the edit ends.

public import PapoFFI

public struct MessageEdit: Sendable {
    public let messageId: String
    fileprivate(set) var text: DraftText
    /// The text that needs no saving. Nil when an earlier edit is not settled: it may fail yet.
    fileprivate var saved: String?
    /// Those of an earlier change that is not settled, which this one takes the place of.
    fileprivate let cards: [FfiEmbedInput]?
    /// Whether something is left of the message without its text.
    fileprivate let canBeEmptied: Bool
    /// Whether it is on its way into the outbox. The field holds it until it is in there.
    public fileprivate(set) var isSaving = false
    /// Whether the outbox did not take it, until its text changes.
    public fileprivate(set) var isRefused = false
    /// Whether the message was deleted meanwhile, which leaves nothing to save the edit in.
    public fileprivate(set) var isGone = false

    public var canBeSaved: Bool { !isSaving && !isGone && (canBeEmptied || text.hasContent) }
}

extension Composer {
    /// What the field shows: the edit, or else the draft.
    public var text: DraftText { edit?.text ?? draft.text }

    /// Puts a message's text into the field, with an edit of it that is still on its way or failed.
    /// Replaces another edit. Does nothing while one is being saved.
    public func startEditing(_ message: MessageRow) {
        guard edit?.messageId != message.id, edit?.isSaving != true,
            let written = try? session.decodeComposerMentions(wire: message.wireText)
        else { return }
        let text = DraftText(written)
        edit = MessageEdit(
            messageId: message.id, text: text,
            saved: message.edit == nil ? text.wireText : nil,
            cards: message.changedCards,
            canBeEmptied: !message.attachments.isEmpty || message.hasCustomCards)
    }

    /// Finds out whether the message being edited was deleted, by what `window` knows. What was
    /// written then stays in the field until the person ends the edit: it would be lost with a save
    /// that the server refuses, and there is no row any more to say so.
    public func checkEdited(in window: ConversationWindow) async {
        guard let messageId = edit?.messageId,
            case .deleted = await window.original(messageId),
            edit?.messageId == messageId
        else { return }
        edit?.isGone = true
    }

    /// Ends the edit without saving it. Does nothing while it is being saved.
    public func cancelEditing() {
        guard edit?.isSaving == false else { return }
        edit = nil
    }

    /// Hands the edit to the outbox, which sends it once online, and ends it. It stays in the field
    /// when the outbox does not take it, or when more was written meanwhile.
    public func saveEdit() {
        guard let edit, edit.canBeSaved else { return }
        let text = edit.text.wireText
        guard text != edit.saved else { return cancelEditing() }
        self.edit?.isSaving = true
        self.edit?.isRefused = false
        saving = Task {
            do {
                try await session.edit(
                    messageId: edit.messageId, channelId: channelId, text: text,
                    cards: edit.cards)
                self.edit?.saved = text
            } catch {
                self.edit?.isRefused = true
            }
            self.edit?.isSaving = false
            if let now = self.edit?.text, now.wireText == self.edit?.saved { cancelEditing() }
        }
    }

    /// Changes the text of the edit, as `editText` does for the draft. Others do not see typing.
    func editEdit(_ change: (inout DraftText) -> Void) {
        guard let before = edit?.text else { return }
        var text = before
        change(&text)
        edit?.text = text
        if text.text != before.text { edit?.isRefused = false }
    }
}
