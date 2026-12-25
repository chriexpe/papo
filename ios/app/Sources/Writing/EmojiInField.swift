//! The server's emoji in the text view: each is a single character there, which knows what it stands
//! for and has a picture as high as a line.

import PapoModel
import SwiftUI

extension NSAttributedString.Key {
    /// What a character stands for: the emoji's ID and its name with the colons. Strings, since UIKit
    /// may have to store what is in the text.
    fileprivate static let serverEmoji = NSAttributedString.Key("PapoServerEmoji")
}

extension NSAttributedString {
    var shown: ShownText {
        let places = Array(string.utf16).enumerated().filter { $1 == ShownText.picture }
        let emoji = places.compactMap { offset, _ -> ShownText.Emoji? in
            let value = attribute(.serverEmoji, at: offset, effectiveRange: nil)
            guard let parts = value as? [String], parts.count == 2 else { return nil }
            return ShownText.Emoji(offset: offset, id: parts[0], name: parts[1])
        }
        return ShownText(text: string, emoji: emoji)
    }
}

extension NSMutableAttributedString {
    /// Makes the characters stand for these emoji, and no others. They get their pictures from `draw`.
    func mark(_ emoji: [ShownText.Emoji]) {
        guard shown.emoji != emoji else { return }
        let all = NSRange(location: 0, length: length)
        beginEditing()
        removeAttribute(.serverEmoji, range: all)
        removeAttribute(.attachment, range: all)
        for emoji in emoji {
            addAttribute(
                .serverEmoji, value: [emoji.id, emoji.name],
                range: NSRange(location: emoji.offset, length: 1))
        }
        endEditing()
    }

    /// `pictures` by the emoji's ID. What has its picture already is left alone.
    func draw(_ pictures: [String: UIImage], in bounds: CGRect) {
        for emoji in shown.emoji {
            guard let picture = pictures[emoji.id] else { continue }
            let now = attribute(.attachment, at: emoji.offset, effectiveRange: nil)
            if let now = now as? NSTextAttachment, now.image === picture, now.bounds == bounds {
                continue
            }
            let attachment = NSTextAttachment(data: nil, ofType: nil)
            attachment.image = picture
            attachment.bounds = bounds
            attachment.accessibilityLabel = emoji.name
            addAttribute(
                .attachment, value: attachment, range: NSRange(location: emoji.offset, length: 1))
        }
    }
}
