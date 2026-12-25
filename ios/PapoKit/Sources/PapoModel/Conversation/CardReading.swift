//! All that the server has of a page, for the panel behind a card's "Read more".

public import Foundation
public import PapoFFI

extension LinkCard {
    /// Which of its pictures go side by side: up to four, and none is left out.
    public var pictureGroups: [Range<Int>] {
        stride(from: 0, to: pictures.count, by: 4).map { $0..<min($0 + 4, pictures.count) }
    }

    /// What the page says, for the clipboard.
    public var copiedText: String? { source.copyText() }

    /// `words` with the web addresses in them as links.
    public static func linked(_ words: String) -> AttributedString {
        var linked = AttributedString(words)
        for address in cardWebAddresses(text: words) {
            // The SDK counts as UIKit does.
            let units = NSRange(
                location: Int(address.range.start),
                length: Int(address.range.end - address.range.start))
            guard let url = URL(string: address.url), let place = Range(units, in: words),
                let start = AttributedString.Index(place.lowerBound, within: linked),
                let end = AttributedString.Index(place.upperBound, within: linked)
            else { continue }
            linked[start..<end].link = url
        }
        return linked
    }
}
