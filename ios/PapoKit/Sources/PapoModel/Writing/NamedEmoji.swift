//! Which names in a text that is being written will be one of the server's emoji once it is sent.
//! That is the SDK's to say, which tells what is in a text but not where. So the names are looked up
//! here, and only believed when the SDK finds the same ones.

import Foundation
public import PapoFFI

/// An emoji in a text that is being written, where it stands by its name.
public struct NamedEmoji: Hashable, Sendable {
    public let id: String
    /// With a colon before and after it, as it is sent.
    public let name: String
    /// Of the name, in UTF-16 units.
    public let range: Range<Int>

    public init(id: String, name: String, range: Range<Int>) {
        self.id = id
        self.name = name
        self.range = range
    }
}

extension CustomEmojis {
    /// In text order. None at all when the SDK finds others than this does, for example one that is
    /// part of a web address: nobody is then shown an emoji that will not be sent.
    public func named(in draft: DraftText) -> [NamedEmoji] {
        let units = Array(draft.text.utf16)
        let colons = units.indices.filter { units[$0] == 0x3A }
        guard colons.count > 1, !all.isEmpty else { return [] }

        let names = names(between: colons, in: units, not: draft.rangesWithoutEmoji)
        guard !names.isEmpty else { return [] }
        let sent = MessageText(parse(draft.wireText).blocks())
        // Any further ones stay names there as well.
        let drawn = Array(names.prefix(MessageTextReader.mostEmoji))
        return drawn.map(\.id) == sent.emojiIds ? drawn : []
    }

    /// A name goes from one colon to the next. When that is none, the second colon may begin one.
    private func names(
        between colons: [Int], in units: [UInt16], not excluded: [Range<Int>]
    ) -> [NamedEmoji] {
        var names: [NamedEmoji] = []
        var place = 0
        while place + 1 < colons.count {
            let range = colons[place]..<(colons[place + 1] + 1)
            let name = String(decoding: units[range], as: UTF16.self)
            if let emoji = named(String(name.dropFirst().dropLast())),
                !excluded.contains(where: range.overlaps)
            {
                names.append(NamedEmoji(id: emoji.id, name: name, range: range))
                place += 2
            } else {
                place += 1
            }
        }
        return names
    }
}

extension DraftText {
    /// Where names in colons stay what they are.
    fileprivate var rangesWithoutEmoji: [Range<Int>] {
        (analysis?.preview ?? []).compactMap { span in
            switch span.kind {
            case .code, .codeBlock, .link, .mention: span.range.utf16
            default: nil
            }
        }
    }
}
