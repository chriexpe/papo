//! The field a message is written in, on glass, with its files above it, what went wrong with the
//! last one below it, and the button that attaches files beside it.
//! What is written, stored and sent is `Composer`'s; this keeps the field and the draft the same.

import PapoModel
import SwiftUI

struct ComposerBar: View {
    let composer: Composer
    /// What the empty field says, in the person's language.
    let prompt: String
    /// A message went off.
    let sent: () -> Void

    @State private var field = Field()

    private struct Field: Equatable {
        var text = ""
        var selection: TextSelection?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !composer.draft.attachments.isEmpty { AttachmentTray(composer: composer) }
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
                .padding(.vertical, 13)
                .accessibilityIdentifier("message")
                SendButton(isReady: composer.canSend, isSending: composer.isSending) {
                    composer.send()
                    sent()
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            ComposerNotes(composer: composer)
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24, style: .continuous))
        .attachButton(for: composer)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onChange(of: composer.draft.text.text, initial: true) { _, written in show(written) }
        .onChange(of: field) { before, _ in take(before) }
    }

    /// With files in it, a message needs no words.
    private var hint: String {
        composer.draft.attachments.isEmpty ? prompt : String(localized: "Add a message")
    }

    /// The draft changed without the field: it was stored earlier, sent, or came back.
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
