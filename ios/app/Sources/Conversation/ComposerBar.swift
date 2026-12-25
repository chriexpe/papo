//! The field a message is written in, on glass, with its files above it, what went wrong with the
//! last one below it, and the button that attaches files beside it.
//! What is written, stored and sent is `Composer`'s.

import PapoModel
import SwiftUI

struct ComposerBar<Subject: View>: View {
    let composer: Composer
    let account: OpenAccount
    /// What the empty field says, in the person's language.
    let prompt: String
    /// Who else is typing.
    let typing: TypingLine?
    /// Whether the messages may move for the pill that says so.
    let typingMovesMessages: Bool
    let isWriting: Binding<Bool>
    /// Set to the message that what is written is about, for the list to light it.
    @Binding var target: String?
    /// The panel over this, with every emoji.
    let panel: ComposerPanel
    /// What stands over the field.
    @ViewBuilder let subject: Subject
    /// A message went off.
    let sent: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            subject
            if composer.edit == nil, !composer.draft.attachments.isEmpty {
                AttachmentTray(composer: composer)
            }
            HStack(alignment: .bottom, spacing: 0) {
                MessageField(
                    composer: composer, account: account, hint: hint, isWriting: isWriting,
                    returned: returned)
                EmojiButton(
                    panel: panel, isWriting: isWriting, offersGifs: composer.edit == nil)
                if let edit = composer.edit {
                    SaveButton(
                        isReady: edit.canBeSaved, isSaving: edit.isSaving, action: finish)
                } else {
                    SendButton(
                        isReady: composer.canSend, isSending: composer.isSending, action: finish)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            ComposerNotes(composer: composer)
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24, style: .continuous))
        .typingPill(typing, movesMessages: typingMovesMessages)
        .attachButton(for: composer)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onChange(of: composer.target, initial: true) { _, messageId in target = messageId }
    }

    /// What the return key does in place of breaking the line.
    private var returned: (() -> Void)? {
        model.settings.sendsOnReturn ? { finish() } : nil
    }

    /// Sends what is written, or saves the edit. The return key can ask for it when there is nothing
    /// to send, or while it is on its way.
    private func finish() {
        if composer.edit != nil {
            composer.saveEdit()
        } else if composer.canSend {
            composer.send()
            sent()
        }
    }

    /// An edit does not need to say where its message is, and with files a message needs no words.
    private var hint: String {
        if composer.edit != nil { return String(localized: "Message") }
        return composer.draft.attachments.isEmpty ? prompt : String(localized: "Add a message")
    }
}
