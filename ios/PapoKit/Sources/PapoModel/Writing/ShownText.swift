//! What the field shows of a text that is being written: the same, but for the server's emoji. Each of
//! them is a single character there, for its picture, and a name in colons in the text that is sent.
//! This has both and takes a place in the one to its place in the other. All positions count UTF-16
//! units.

import Foundation

public struct ShownText: Sendable {
    public struct Emoji: Hashable, Sendable {
        /// Of its character in the text that is shown.
        public let offset: Int
        public let id: String
        /// With a colon before and after it, as it is sent.
        public let name: String

        public init(offset: Int, id: String, name: String) {
            self.offset = offset
            self.id = id
            self.name = name
        }

        /// How much longer the name is than the character.
        fileprivate var surplus: Int { name.utf16.count - 1 }
    }

    /// The character that text views put a picture in the place of.
    public static let picture: UInt16 = 0xFFFC

    public let text: String
    /// In text order.
    public let emoji: [Emoji]

    /// What a text view has in it.
    public init(text: String, emoji: [Emoji]) {
        self.text = text
        self.emoji = emoji
    }

    /// What there is to show of `draft`. `named` are the names in it that have a picture, in text
    /// order. One that the caret is in the middle of stays a name, which the person is changing.
    public init(of draft: DraftText, drawing named: [NamedEmoji]) {
        let selection = draft.selectionUtf16
        var units = Array(draft.text.utf16)
        var emoji: [Emoji] = []
        var saved = 0
        for name in named where !name.range.isSplit(by: selection) {
            let offset = name.range.lowerBound - saved
            units.replaceSubrange(offset..<(offset + name.range.count), with: [Self.picture])
            emoji.append(Emoji(offset: offset, id: name.id, name: name.name))
            saved += name.range.count - 1
        }
        text = emoji.isEmpty ? draft.text : String(decoding: units, as: UTF16.self)
        self.emoji = emoji
    }

    /// The text as it is written, with the names.
    public var written: String {
        guard !emoji.isEmpty else { return text }
        var units = Array(text.utf16)
        for emoji in emoji.reversed() {
            units.replaceSubrange(emoji.offset...emoji.offset, with: emoji.name.utf16)
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// What is written in a part of what is shown.
    public func written(in shown: Range<Int>) -> String {
        let units = Array(written.utf16)
        return String(
            decoding: units[writtenRange(shown).clamped(to: 0..<units.count)], as: UTF16.self)
    }

    public func writtenRange(_ shown: Range<Int>) -> Range<Int> {
        writtenOffset(shown.lowerBound)..<writtenOffset(shown.upperBound)
    }

    public func shownRange(_ written: Range<Int>) -> Range<Int> {
        shownOffset(written.lowerBound)..<shownOffset(written.upperBound)
    }

    private func writtenOffset(_ shown: Int) -> Int {
        emoji.prefix { $0.offset < shown }.reduce(shown) { $0 + $1.surplus }
    }

    /// Behind the picture for a place inside its name.
    private func shownOffset(_ written: Int) -> Int {
        var offset = written
        for emoji in emoji where offset > emoji.offset {
            offset = max(emoji.offset + 1, offset - emoji.surplus)
        }
        return offset
    }
}

extension ShownText: Equatable {
    /// Unit by unit: two texts that read the same can differ in them, and so in every position.
    public static func == (one: ShownText, other: ShownText) -> Bool {
        one.text.utf16.elementsEqual(other.text.utf16) && one.emoji == other.emoji
    }
}

extension Range<Int> {
    /// Whether one end of `selection` is inside this, and not at its edge.
    fileprivate func isSplit(by selection: Range<Int>) -> Bool {
        [selection.lowerBound, selection.upperBound].contains { $0 > lowerBound && $0 < upperBound }
    }
}
