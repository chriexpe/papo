//! The field a message is written in, on glass, with its files above it, what went wrong with the
//! last one below it, and the button that attaches files beside it. A voice message is recorded in the
//! field's place.
//! What is written, stored and sent is `Composer`'s.

import PapoModel
import SwiftUI

struct ComposerBar<Subject: View>: View {
    let composer: Composer
    let account: OpenAccount
    /// What the empty field says, in the person's language.
    let prompt: String
    /// What the conversation is called.
    let place: String
    /// Who else is typing.
    let typing: TypingLine?
    /// Whether the messages may move for the pill that says so.
    let typingMovesMessages: Bool
    let isWriting: Binding<Bool>
    /// Set to the message that what is written is about, for the list to light it.
    @Binding var target: String?
    /// The panel over this, with every emoji and GIFs.
    let panel: ComposerPanel
    /// What stands over the field.
    @ViewBuilder let subject: Subject
    /// A message went off.
    let sent: () -> Void

    @Environment(AppModel.self) private var model
    /// Whether the person was writing when the recording began.
    @State private var wroteBefore = false
    @State private var isWritingCards = false

    /// An edit ends it, but takes the field at once.
    private var isRecording: Bool {
        composer.edit == nil && model.voice.isRecording(in: composer)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            subject
            if composer.edit == nil, !composer.draft.attachments.isEmpty {
                AttachmentTray(composer: composer)
            }
            if composer.edit == nil, !composer.draft.cards.isEmpty {
                CardsChip(composer: composer) { isWritingCards = true }
            }
            HStack(alignment: .bottom, spacing: 0) {
                if isRecording {
                    RecorderField(recorder: model.voice)
                } else {
                    let choice = model.pickerChoice(for: composer)
                    FieldWithButtons(
                        makesRoom: choice == .apart,
                        breaksLine: composer.text.text.contains(where: \.isNewline)
                    ) {
                        MessageField(
                            composer: composer, account: account, hint: hint,
                            isWriting: isWriting, returned: returned)
                        PickerButtons(panel: panel, isWriting: isWriting, choice: choice)
                    }
                }
                if let edit = composer.edit {
                    SaveButton(
                        isReady: edit.canBeSaved, isSaving: edit.isSaving, action: finish)
                } else {
                    ComposerSlot(composer: composer, send: finish, record: record)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            ComposerNotes(composer: composer)
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24, style: .continuous))
        .typingPill(typing, movesMessages: typingMovesMessages)
        .attachButton(for: composer) { isWritingCards = true }
        .writesCards(isPresented: $isWritingCards, for: composer, of: account)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .onChange(of: composer.target, initial: true) { _, messageId in target = messageId }
        .onChange(of: isRecording) { _, isRecording in
            if isRecording { panel.close() } else if wroteBefore { isWriting.wrappedValue = true }
        }
        .onChange(of: composer.edit == nil) { _, isDraft in
            if !isDraft, model.voice.isRecording(in: composer) { model.voice.stop() }
        }
        .onDisappear {
            wroteBefore = false
            model.voice.leave(composer)
        }
    }

    /// The keyboard goes with the field, and comes back with it for whoever was writing.
    private func record() {
        wroteBefore = isWriting.wrappedValue
        model.record(in: composer, called: place)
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
        } else if !composer.cardIssues.isEmpty {
            isWritingCards = true
        } else if composer.canSend {
            composer.send()
            sent()
        }
    }

    /// An edit does not need to say where its message is, and with files or cards a message needs no words.
    private var hint: String {
        if composer.edit != nil { return String(localized: "Message") }
        let draft = composer.draft
        let isAlone = draft.attachments.isEmpty && draft.cards.isEmpty
        return isAlone ? prompt : String(localized: "Add a message")
    }
}
