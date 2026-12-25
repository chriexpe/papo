//! What to replace in one text to get another, so that a text view keeps everything around it: its caret,
//! what can be undone, and what the keyboard knows of the words.

import Foundation

public struct TextChange: Equatable, Sendable {
    /// In the text before, in UTF-16 units. Never in the middle of a character.
    public let range: Range<Int>
    public let words: String
    /// Nothing is left of the text before.
    public let isWhole: Bool

    /// Nil when both are the same, unit by unit.
    public init?(from before: String, to after: String) {
        let old = Array(before.utf16)
        let new = Array(after.utf16)
        // Not `==` on the strings: that takes an accent typed as its own character for the same.
        guard old != new else { return nil }
        var start = zip(old, new).prefix { $0 == $1 }.count
        while !before.hasCharacter(at: start) || !after.hasCharacter(at: start) { start -= 1 }
        var rest = zip(old[start...].reversed(), new[start...].reversed()).prefix { $0 == $1 }.count
        while !before.hasCharacter(at: old.count - rest)
            || !after.hasCharacter(at: new.count - rest)
        {
            rest -= 1
        }
        range = start..<(old.count - rest)
        words = String(decoding: new[start..<(new.count - rest)], as: UTF16.self)
        isWhole = range == 0..<old.count
    }
}

extension String {
    /// Whether a whole character begins at this UTF-16 offset, or the text ends there.
    fileprivate func hasCharacter(at offset: Int) -> Bool {
        String.Index(String.Index(utf16Offset: offset, in: self), within: self) != nil
    }
}
