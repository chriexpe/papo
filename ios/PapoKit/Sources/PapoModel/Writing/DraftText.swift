//! The text being written, its caret, and the mentions in it, which stay with their words as the
//! text around them changes. All positions count UTF-16 units, as text views and the SDK do. What
//! a mention or a suggestion query looks like is the SDK's.

import Foundation
public import PapoFFI

public struct DraftText: Equatable, Sendable {
    public private(set) var text = ""
    public private(set) var selectionUtf16 = 0..<0
    /// In text order, never overlapping. Each still covers exactly the words it was made with.
    public private(set) var mentions: [FfiComposerMention] = []

    public init() {}

    /// Stored text and the mentions the SDK found in it, with the caret at the end.
    public init(_ stored: FfiDecodedMentions) {
        text = stored.text
        mentions = stored.bindings
        select(text.utf16.count..<text.utf16.count)
    }

    /// Whether it says anything.
    var hasContent: Bool { text.contains { !$0.isWhitespace } }

    /// The text as sent and stored, where a mention names a person's ID.
    public var wireText: String {
        // Refused only when a mention does not fit the text. The words then go as plain text.
        (try? encodeComposerMentions(text: text, bindings: mentions)) ?? text
    }

    /// How the text is styled, and what the caret asks suggestions for. Nothing is suggested while
    /// text is selected.
    public var analysis: FfiComposerAnalysis? {
        var analysis = try? analyzeComposer(
            text: text, caretUtf16: UInt64(selectionUtf16.upperBound), bindings: mentions)
        if !selectionUtf16.isEmpty {
            analysis?.mention = nil
            analysis?.emoji = nil
        }
        return analysis
    }

    /// Moves the caret, or selects.
    public mutating func select(_ range: Range<Int>) {
        selectionUtf16 = range.clamped(to: 0..<text.utf16.count)
    }

    /// As `select`, with positions of the text that a view holds. Those that this text does not have
    /// move nothing: a view may tell of a selection before the edit it belongs to.
    public mutating func select(_ range: Range<String.Index>) {
        guard let start = offsetUtf16(of: range.lowerBound),
            let end = offsetUtf16(of: range.upperBound)
        else { return }
        select(start..<end)
    }

    /// Looks for the position. Converting one that belongs to another text can stop the program.
    private func offsetUtf16(of position: String.Index) -> Int? {
        if position == text.endIndex { return text.utf16.count }
        return zip(text.utf16.indices, 0...).first { index, _ in index == position }?.1
    }

    /// Takes what a text view holds after any edit, with the caret after the change.
    ///
    /// The last selection tells which of two equal stretches was edited, so report it first.
    public mutating func edit(to newText: String) {
        let old = Array(text.utf16)
        let new = Array(newText.utf16)
        // Not `==` on the strings: that takes an accent typed as its own character for the same.
        guard old != new else { return }
        let replaced = replacedRange(from: old, to: new, selection: selectionUtf16)
        take(newText, replacing: replaced)
    }

    /// Puts `words` where the caret is, or in place of what is selected, and the caret after them, as
    /// typing them would.
    public mutating func put(_ words: String) {
        put(words, replacing: selectionUtf16)
    }

    /// Puts `token` in place of `range` with exactly one space after it.
    public mutating func insert(_ token: String, replacing range: Range<Int>) {
        let units = Array(text.utf16)
        let range = range.clamped(to: 0..<units.count)
        let spaces = units[range.upperBound...].prefix { $0 == 0x20 || $0 == 0x09 }.count
        put(token + " ", replacing: range.lowerBound..<(range.upperBound + spaces))
    }

    /// As `insert`, with a mention of a person.
    public mutating func mention(userId: String, name: String, replacing range: Range<Int>) {
        let words = "@\(name)"
        insert(words, replacing: range)
        let end = selectionUtf16.lowerBound - 1
        let mention = FfiComposerMention(
            userId: userId,
            range: FfiTextRange(utf16: (end - words.utf16.count)..<end),
            text: words)
        let index = mentions.firstIndex { $0.range.start > mention.range.start }
        mentions.insert(mention, at: index ?? mentions.endIndex)
    }

    /// Puts `earlier` on lines of its own before this text, with the caret at the end.
    public mutating func prepend(_ earlier: DraftText) {
        guard !earlier.text.isEmpty else { return }
        guard !text.isEmpty else {
            self = earlier
            select(text.utf16.count..<text.utf16.count)
            return
        }
        let moved = earlier.text.utf16.count + 1
        text = earlier.text + "\n" + text
        mentions = earlier.mentions + mentions.map { $0.moved(by: moved) }
        select(text.utf16.count..<text.utf16.count)
    }

    private mutating func put(_ words: String, replacing range: Range<Int>) {
        let start = String.Index(utf16Offset: range.lowerBound, in: text)
        let end = String.Index(utf16Offset: range.upperBound, in: text)
        take(text.replacingCharacters(in: start..<end, with: words), replacing: range)
    }

    /// Adopts `newText`, which differs from the text only where it replaced `replaced`.
    private mutating func take(_ newText: String, replacing replaced: Range<Int>) {
        let growth = newText.utf16.count - text.utf16.count
        mentions = mentions.compactMap { mention in
            let range = mention.range.utf16
            if range.upperBound <= replaced.lowerBound {
                let touched = range.upperBound == replaced.lowerBound
                return touched && newText.hasWord(at: range.upperBound) ? nil : mention
            }
            if range.lowerBound >= replaced.upperBound {
                let touched = range.lowerBound == replaced.upperBound
                let start = range.lowerBound + growth
                return touched && newText.hasWord(before: start) ? nil : mention.moved(by: growth)
            }
            return nil
        }
        text = newText
        let caret = replaced.upperBound + growth
        select(caret..<caret)
    }
}

/// The part of `old` that was replaced to give `new`.
private func replacedRange(
    from old: [UInt16], to new: [UInt16], selection: Range<Int>
) -> Range<Int> {
    let growth = new.count - old.count
    var likely = [selection]
    if selection.isEmpty, growth < 0 {
        let caret = selection.lowerBound
        likely.append(max(caret + growth, 0)..<caret)
        likely.append(caret..<min(caret - growth, old.count))
    }
    let fitting = likely.first { range in
        let inserted = range.count + growth
        return inserted >= 0
            && old[..<range.lowerBound] == new[..<range.lowerBound]
            && old[range.upperBound...] == new[(range.lowerBound + inserted)...]
    }
    if let fitting { return fitting }
    let start = zip(old, new).prefix { $0 == $1 }.count
    let end = zip(old[start...].reversed(), new[start...].reversed()).prefix { $0 == $1 }.count
    return start..<(old.count - end)
}

extension String {
    /// Whether a letter, digit or underscore starts at this UTF-16 offset.
    fileprivate func hasWord(at offset: Int) -> Bool {
        let index = Index(utf16Offset: offset, in: self)
        return index < endIndex && unicodeScalars[index].isWord
    }

    /// Whether a letter, digit or underscore ends at this UTF-16 offset.
    fileprivate func hasWord(before offset: Int) -> Bool {
        let index = Index(utf16Offset: offset, in: self)
        return index > startIndex && unicodeScalars[unicodeScalars.index(before: index)].isWord
    }
}

extension Unicode.Scalar {
    fileprivate var isWord: Bool {
        properties.isAlphabetic || properties.numericType != nil || self == "_"
    }
}

extension FfiComposerMention {
    fileprivate func moved(by utf16: Int) -> FfiComposerMention {
        let range = range.utf16
        var moved = self
        moved.range = FfiTextRange(utf16: (range.lowerBound + utf16)..<(range.upperBound + utf16))
        return moved
    }
}

extension FfiTextRange {
    public init(utf16 range: Range<Int>) {
        self.init(start: UInt64(range.lowerBound), end: UInt64(range.upperBound))
    }

    public var utf16: Range<Int> { Int(start)..<Int(end) }
}
