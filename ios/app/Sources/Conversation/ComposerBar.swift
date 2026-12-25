//! The field a message is written in, on glass, with what went wrong with the last one below it.
//! What is written, stored and sent is `Composer`'s; this keeps the field and the draft the same.

import PapoModel
import SwiftUI

struct ComposerBar<Subject: View>: View {
    let composer: Composer
    /// What the empty field says, in the person's language.
    let prompt: String
    let isWriting: FocusState<Bool>.Binding
    /// Set to the message that what is written is about, for the list to light it.
    @Binding var target: String?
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
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onChange(of: composer.text.text, initial: true) { _, written in show(written) }
        .onChange(of: composer.target, initial: true) { _, messageId in target = messageId }
        .onChange(of: field) { before, _ in take(before) }
    }

    /// An edit does not need to say where its message is.
    private var hint: String { composer.edit == nil ? prompt : String(localized: "Message") }

    /// The text changed without the field: it was stored earlier, sent, or came back, or an edit
    /// started or ended.
    private func show(_ written: String) {
        guard !written.utf16.elementsEqual(field.text.utf16) else { return }
        // Without a selection the caret goes to the end. The old one may lie past the text.
        field = Field(text: written)
    }

    private func take(_ before: Field) {
        composer.editText { draft in
            draft.edit(to: field.text)
            // One that did not change with the text is still about the text before.
            guard field.selection != before.selection,
                case .selection(let range) = field.selection?.indices
            else { return }
            draft.select(range)
        }
    }
}
