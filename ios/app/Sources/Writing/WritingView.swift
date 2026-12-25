//! The text view in which a message is written: how high it is, and what goes in and out of it, which
//! is plain text however the words look meanwhile.

import PapoModel
import SwiftUI

final class WritingView: UITextView {
    /// As high as the buttons beside it.
    private static let leastHeight: CGFloat = 48
    private static let mostLines: CGFloat = 6

    private var laidOutSize = CGSize.zero

    /// Shift and Return on a keyboard with keys, which break the line in any case.
    private(set) var isBreakingLine = false

    init() {
        super.init(frame: .zero, textContainer: nil)
        backgroundColor = .clear
        // SwiftUI's tint does not reach it.
        tintColor = UIColor(Color.papoLink)
        textContainer.lineFragmentPadding = 0
        contentInsetAdjustmentBehavior = .never
        // Else a tap on the clock would scroll neither it nor the messages.
        scrollsToTop = false
        // Text alone is sent. Of a Genmoji in it only an empty place would arrive.
        supportsAdaptiveImageGlyph = false
        // They write into the text itself, where they would pass for words of the person's.
        inlinePredictionType = .no
        // In a panel of its own: inside the text it needs the looks of the words for itself.
        writingToolsBehavior = .limited
        allowedWritingToolsResultOptions = .plainText
        accessibilityIdentifier = "message"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not made from a nib") }

    /// Also what an input method has not finished yet.
    var shown: ShownText { textStorage.shown }

    /// The caret or what is selected, in the text that is shown.
    var caret: Range<Int> {
        get { Range(selectedRange) ?? 0..<0 }
        set { selectedRange = NSRange(newValue) }
    }

    /// Shows another text. That can be undone, as if it had been typed.
    func show(_ new: ShownText) {
        if let change = TextChange(from: shown.text, to: new.text) {
            replace(change.range, with: change.words)
            // UIKit does not say whether it takes the character for a picture like any other.
            if !shown.text.utf16.elementsEqual(new.text.utf16) {
                text = new.text
                undoManager?.removeAllActions()
            }
        }
        textStorage.mark(new.emoji)
    }

    private func replace(_ range: Range<Int>, with words: String) {
        guard let start = position(from: beginningOfDocument, offset: range.lowerBound),
            let end = position(from: start, offset: range.count),
            let place = textRange(from: start, to: end)
        else { return }
        replace(place, withText: words)
    }

    // MARK: - Size

    /// One line of plain text stands in the middle of the least height.
    func makeRoom(forLinesOf font: UIFont) {
        let above = max(13, (Self.leastHeight - font.lineHeight) / 2)
        // Whole points, so that the least height is not exceeded by a part of one.
        let inset = UIEdgeInsets(top: above, left: 0, bottom: above.rounded(.down), right: 0)
        if textContainerInset != inset { textContainerInset = inset }
    }

    /// What it needs for all of its text, up to the height from which on it scrolls.
    func height(inWidth width: CGFloat, plainFont: UIFont) -> CGFloat {
        let insets = textContainerInset.top + textContainerInset.bottom
        let most = plainFont.lineHeight * Self.mostLines + insets
        let whole = sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return max(Self.leastHeight, min(whole, most).rounded(.up))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        // It scrolled to the caret before it grew for it.
        if contentSize.height <= bounds.height {
            contentOffset = .zero
        } else {
            scrollRangeToVisible(selectedRange)
        }
    }

    // MARK: - The return key

    /// What the keyboard writes on its return key, also while it is open.
    func nameReturnKey(_ type: UIReturnKeyType) {
        guard returnKeyType != type else { return }
        returnKeyType = type
        if isFirstResponder { reloadInputViews() }
    }

    override var keyCommands: [UIKeyCommand]? {
        let command = UIKeyCommand(
            input: "\r", modifierFlags: .shift, action: #selector(breakLine))
        // Else the text view takes it for the return key alone.
        command.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [command]
    }

    @objc private func breakLine() {
        isBreakingLine = true
        insertText("\n")
        isBreakingLine = false
    }

    // MARK: - The pasteboard

    /// UIKit would copy the looks as well, which are the signs' and mean nothing elsewhere, and
    /// pictures in place of the emoji's names.
    override func copy(_ sender: Any?) {
        guard !caret.isEmpty else { return }
        UIPasteboard.general.string = shown.written(in: caret)
    }

    /// UIKit takes the text away, so that it says so and it can be undone.
    override func cut(_ sender: Any?) {
        guard !caret.isEmpty else { return }
        let words = shown.written(in: caret)
        super.cut(sender)
        UIPasteboard.general.string = words
    }

    // MARK: - VoiceOver

    /// An emoji is read out by its name.
    override var accessibilityValue: String? {
        get {
            let shown = shown
            return shown.emoji.isEmpty ? super.accessibilityValue : shown.written
        }
        set { super.accessibilityValue = newValue }
    }
}
