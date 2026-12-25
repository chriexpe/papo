//! A message's text as a row lays it out: blocks one under the other, each made of runs that look
//! the same throughout. `MessageTextReader` makes it from the SDK's parsed tree. Fonts, colours,
//! and what the people it mentions are called are the screen's.

public import Foundation

public struct MessageText: Hashable, Sendable {
    public let blocks: [Block]

    /// Everyone it mentions, for looking up their names.
    public let mentioned: Set<String>

    /// Whether it is one to three of the server's own emoji and nothing else. Those show large.
    public let isLargeEmoji: Bool

    public indirect enum Block: Hashable, Sendable {
        case paragraph([Run])
        /// A paragraph that is cut where its first line ends.
        case oneLine([Run])
        /// From 1, the largest, to 6.
        case heading(level: Int, [Run])
        case quote([Block])
        case list([Item])
        case code(language: String?, text: String)
        case rule
        /// The rows have as many cells as there are columns, or fewer.
        case table(header: [Cell], rows: [[Cell]])
        case blankLine
    }

    public struct Item: Hashable, Sendable {
        public let marker: Marker
        public let blocks: [Block]
    }

    public enum Marker: Hashable, Sendable {
        case bullet
        case number(UInt64)
        case task(isDone: Bool)
    }

    public struct Cell: Hashable, Sendable {
        public let runs: [Run]
        public let alignment: Alignment

        public enum Alignment: Hashable, Sendable {
            case left, center, right
        }
    }

    /// A stretch of text that looks the same throughout.
    public struct Run: Hashable, Sendable {
        public var content: Content
        public var isBold = false
        public var isItalic = false
        public var isStruckThrough = false
        /// Where it leads. The SDK let it through, and it can be opened.
        public var link: URL?
        /// The spoiler it is part of, counted through the message; nil outside of any.
        public var spoiler: Int?

        public enum Content: Hashable, Sendable {
            case text(String)
            case code(String)
            /// A mention, by the person's ID.
            case person(String)
            case everyone
            /// One of the server's own, with its name between colons as it was written.
            case emoji(id: String, name: String)
        }
    }
}

extension [MessageText.Run] {
    /// The spoilers in them.
    public var spoilers: Set<Int> { Set(compactMap(\.spoiler)) }

    /// The server's emoji in them, by ID.
    public var emoji: Set<String> {
        Set(
            compactMap { run in
                if case .emoji(let id, _) = run.content { id } else { nil }
            })
    }
}
