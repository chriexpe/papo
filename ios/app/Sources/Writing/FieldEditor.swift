//! Keeps the text view and the message being written the same, in both directions, gives the words
//! their look, and gives the field the focus. A word that an input method has not finished yet is
//! left alone: the look waits until it is.

import PapoFFI
import PapoModel
import SwiftUI

final class FieldEditor: NSObject {
    /// How everything in the text looks.
    struct Looks: Equatable {
        let fonts: WrittenFonts
        /// Of the server's emoji, by ID.
        let pictures: [String: UIImage]
    }

    /// What a text was given its look for.
    private struct Dressed: Equatable {
        let shown: ShownText
        let mentions: [FfiComposerMention]
        let looks: Looks
    }

    /// What the return key does in place of breaking the line. Nil when it breaks it.
    var returned: (() -> Void)?

    private weak var view: WritingView?
    private var composer: Composer?
    private var looks: Looks?
    private var isWriting: Binding<Bool>?
    /// Nil when something in the text view may have no look yet.
    private var dressed: Dressed?
    /// The message that is edited, if one is.
    private var edited: String?
    /// What the text view tells is this one's own doing.
    private var isShowing = false
    /// The person took back that a name became its emoji. It stays a name until they write on.
    private var isUndone = false

    func makeView() -> WritingView {
        let view = WritingView()
        view.delegate = self
        self.view = view
        looks = nil
        dressed = nil
        return view
    }

    /// Puts what `composer` has into the text view, as far as that shows something else: it was
    /// stored earlier, sent, or came back, an edit started or ended, an emoji was picked, a
    /// suggestion taken, or a name can be shown as its emoji. `shown` is what there is to show of it.
    func show(
        _ shown: ShownText, of composer: Composer, in looks: Looks, isWriting: Binding<Bool>
    ) {
        let looksNew = self.looks != looks
        self.composer = composer
        self.looks = looks
        self.isWriting = isWriting
        guard let view else { return }
        // SwiftUI's tint does not reach it.
        if looksNew { view.tintColor = looks.fonts.tint }
        view.makeRoom(forLinesOf: looks.fonts.plain)

        let replaced = TextChange(from: view.shown.written, to: shown.written)
        let mayDraw = view.markedTextRange == nil && !isUndone
        if replaced != nil || (mayDraw && view.shown != shown) { put(shown, in: view) }
        let messageId = composer.edit?.messageId
        if replaced?.isWhole == true || messageId != edited {
            // Undoing would bring back what was sent, or another message.
            view.undoManager?.removeAllActions()
            edited = messageId
        }
        dress()
    }

    private func put(_ shown: ShownText, in view: WritingView) {
        guard let composer else { return }
        isShowing = true
        defer { isShowing = false }
        // What it has not finished it would write over the other text later.
        if view.markedTextRange != nil { view.unmarkText() }
        view.show(shown)
        view.caret = shown.shownRange(composer.text.selectionUtf16)
        view.scrollRangeToVisible(view.selectedRange)
        isUndone = false
        dressed = nil
    }

    /// At once after each letter, or it would be seen plain before.
    private func dress() {
        guard let view, view.markedTextRange == nil, let looks, let written = composer?.text
        else { return }
        let shown = view.shown
        guard shown.written.utf16.elementsEqual(written.text.utf16) else { return }
        let next = Dressed(shown: shown, mentions: written.mentions, looks: looks)
        guard next != dressed else { return }
        dressed = next
        looks.fonts.dress(view.textStorage, showing: shown, as: WrittenLook(of: written))
        view.textStorage.draw(looks.pictures, in: looks.fonts.emojiBounds)
        writePlain()
        view.invalidateIntrinsicContentSize()
    }

    /// What is typed next begins without the look of the words before it, which could be one that an
    /// unfinished word cannot be read in.
    private func writePlain() {
        guard let view, view.markedTextRange == nil, let looks else { return }
        view.typingAttributes = looks.fonts.plainAttributes
    }

    /// Gives the field the focus or takes it away, unless the person did.
    func follow(isWriting: Bool) {
        guard let view, view.isFirstResponder != isWriting else { return }
        if !isWriting {
            view.resignFirstResponder()
        } else if !view.becomeFirstResponder() {
            self.isWriting?.wrappedValue = false
        }
    }
}

extension FieldEditor: UITextViewDelegate {
    /// The return key arrives here as the line break that it would write. A break inside a longer text
    /// was pasted, and one that an input method asks for ends its word.
    func textView(
        _ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String
    ) -> Bool {
        guard text == "\n", !isShowing, let returned, let view, view.markedTextRange == nil,
            !view.isBreakingLine
        else { return true }
        returned()
        return false
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !isShowing, let view, let composer else { return }
        let undoing = view.undoManager
        isUndone = undoing?.isUndoing == true || undoing?.isRedoing == true
        // Also when what is new says the same as what was there.
        dressed = nil
        let shown = view.shown
        composer.editText { draft in
            draft.edit(to: shown.written)
            draft.select(shown.writtenRange(view.caret))
        }
        view.invalidateIntrinsicContentSize()
        dress()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !isShowing else { return }
        takeCaret()
        writePlain()
        dress()
    }

    /// The tap that gave the field the focus may have moved the caret before that.
    func textViewDidBeginEditing(_ textView: UITextView) {
        isWriting?.wrappedValue = true
        takeCaret()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        isWriting?.wrappedValue = false
        dress()
    }

    /// Only from a field that has the focus. While it has none the draft alone knows the caret, and
    /// one emoji after another goes in there.
    private func takeCaret() {
        guard let view, view.isFirstResponder, let composer else { return }
        let written = composer.text
        let shown = view.shown
        let caret = shown.writtenRange(view.caret)
        // iOS tells of a caret before it tells of the text that it moved with.
        guard written.selectionUtf16 != caret,
            shown.written.utf16.elementsEqual(written.text.utf16)
        else { return }
        composer.editText { $0.select(caret) }
    }
}
