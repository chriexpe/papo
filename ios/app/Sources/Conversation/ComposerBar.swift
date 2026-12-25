//! The field a message is written in, on glass, with its files above it, what went wrong with the
//! last one below it, and the button that attaches files beside it.
//! What is written, stored and sent is `Composer`'s; this keeps the field and the draft the same.

import PapoModel
import SwiftUI

struct ComposerBar<Subject: View>: View {
    let composer: Composer
    /// What the empty field says, in the person's language.
    let prompt: String
    /// Who else is typing.
    let typing: TypingLine?
    /// Whether the messages may move for the pill that says so.
    let typingMovesMessages: Bool
    let isWriting: FocusState<Bool>.Binding
    /// Set to the message that what is written is about, for the list to light it.
    @Binding var target: String?
    /// The panel over this, with every emoji.
    let panel: ComposerPanel
    /// What stands over the field.
    @ViewBuilder let subject: Subject
    /// A message went off.
    let sent: () -> Void

    @State private var field = Field()

    private struct Field: Equatable {
        var text = ""
        var selection: TextSelection?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            subject
            if composer.edit == nil, !composer.draft.attachments.isEmpty {
                AttachmentTray(composer: composer)
            }
            HStack(alignment: .bottom, spacing: 0) {
                TextField(
                    text: $field.text, selection: $field.selection,
                    // The system's grey is too faint on glass with messages under it.
                    prompt: Text(verbatim: hint).foregroundStyle(Color.papoMuted),
                    axis: .vertical
                ) {
                    Text(verbatim: hint)
                }
                .lineLimit(1...6)
                .focused(isWriting)
                .padding(.vertical, 13)
                .accessibilityIdentifier("message")
                EmojiButton(
                    panel: panel, isWriting: isWriting, offersGifs: composer.edit == nil)
                if let edit = composer.edit {
                    SaveButton(isReady: edit.canBeSaved, isSaving: edit.isSaving) {
                        composer.saveEdit()
                    }
                } else {
                    SendButton(isReady: composer.canSend, isSending: composer.isSending) {
                        composer.send()
                        sent()
                    }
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
        .onChange(of: composer.text.text, initial: true) { _, written in show(written) }
        .onChange(of: composer.target, initial: true) { _, messageId in target = messageId }
        .onChange(of: field) { before, _ in take(before) }
        // The tap that gave the field the focus may have moved the caret before that.
        .onChange(of: isWriting.wrappedValue) { composer.editText(takeCaret) }
    }

    /// An edit does not need to say where its message is, and with files a message needs no words.
    private var hint: String {
        if composer.edit != nil { return String(localized: "Message") }
        return composer.draft.attachments.isEmpty ? prompt : String(localized: "Add a message")
    }

    /// The text changed without the field: it was stored earlier, sent, or came back, an edit started
    /// or ended, an emoji was picked, or a suggestion taken.
    private func show(_ written: String) {
        guard !written.utf16.elementsEqual(field.text.utf16) else { return }
        // Not the old selection, which may lie past the text.
        field = Field(text: written, selection: caret(in: written))
    }

    /// Where the person goes on writing, behind what was put in the middle of the text. Nil leaves the
    /// caret at the end.
    private func caret(in written: String) -> TextSelection? {
        let caret = composer.text.selectionUtf16.upperBound
        guard isWriting.wrappedValue, caret < written.utf16.count else { return nil }
        return TextSelection(insertionPoint: String.Index(utf16Offset: caret, in: written))
    }

    private func take(_ before: Field) {
        composer.editText { draft in
            draft.edit(to: field.text)
            // One that did not change with the text is still about the text before.
            if field.selection != before.selection { takeCaret(&draft) }
        }
    }

    /// Only from a field that has the focus. While it has none the draft alone knows the caret, and
    /// one emoji after another goes in there.
    private func takeCaret(_ draft: inout DraftText) {
        guard isWriting.wrappedValue, case .selection(let range) = field.selection?.indices
        else { return }
        draft.select(range)
    }
}
