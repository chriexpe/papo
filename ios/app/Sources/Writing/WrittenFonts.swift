//! The fonts and colours that show the look of the words in the field, in one size of text.

import PapoModel
import SwiftUI

struct WrittenFonts: Equatable {
    let textSize: DynamicTypeSize
    /// Of words without any look.
    let plain: UIFont
    private let colours: LookColours

    init(_ textSize: DynamicTypeSize, in colours: LookColours) {
        self.textSize = textSize
        self.colours = colours
        plain = Self.font(.body, textSize)
    }

    /// The caret, and what is selected.
    var tint: UIColor { UIColor(colours.link) }

    var plainAttributes: [NSAttributedString.Key: Any] { attributes(of: WrittenLook.Style()) }

    /// An emoji of the server's is as high as a line, so that none grows for it.
    var emojiBounds: CGRect {
        CGRect(x: 0, y: plain.descender, width: plain.lineHeight, height: plain.lineHeight)
    }

    /// Gives all of `text`, in which `shown` stands, the look of what is written there. Takes away
    /// only what this puts there itself: the keyboard and dictation keep marks of their own in it.
    func dress(_ text: NSMutableAttributedString, showing shown: ShownText, as look: WrittenLook) {
        let all = NSRange(location: 0, length: text.length)
        text.beginEditing()
        text.removeAttribute(.backgroundColor, range: all)
        text.removeAttribute(.strikethroughStyle, range: all)
        for run in look.runs {
            text.addAttributes(
                attributes(of: run.style), range: NSRange(shown.shownRange(run.range)))
        }
        text.endEditing()
    }

    private func attributes(of style: WrittenLook.Style) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(of: style), .foregroundColor: colour(of: style),
        ]
        if style.isCode { attributes[.backgroundColor] = UIColor(colours.tile) }
        if style.isStruckThrough {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        return attributes
    }

    private func colour(of style: WrittenLook.Style) -> UIColor {
        if style.isLink || style.isMention { return UIColor(colours.link) }
        return style.isQuoted ? UIColor(colours.muted) : .label
    }

    private func font(of style: WrittenLook.Style) -> UIFont {
        var font = style.headingLevel.map { Self.font(Self.heading($0), textSize) } ?? plain
        if style.isCode { font = .monospacedSystemFont(ofSize: font.pointSize, weight: .regular) }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if style.isBold || style.isMention || style.headingLevel != nil {
            traits.insert(.traitBold)
        }
        if style.isItalic { traits.insert(.traitItalic) }
        guard !traits.isEmpty else { return font }
        // Of a font that has no such letters the plain ones stay.
        return font.fontDescriptor.withSymbolicTraits(traits)
            .map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
    }

    /// As large as in a message.
    private static func heading(_ level: Int) -> UIFont.TextStyle {
        switch level {
        case 1: .title2
        case 2: .title3
        case 3: .body
        default: .subheadline
        }
    }

    private static func font(_ style: UIFont.TextStyle, _ textSize: DynamicTypeSize) -> UIFont {
        .preferredFont(
            forTextStyle: style,
            compatibleWith: UITraitCollection(
                preferredContentSizeCategory: UIContentSizeCategory(textSize)))
    }
}
