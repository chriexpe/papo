//! Every emoji as the rows of a grid: a heading for each section, and the section's emoji under it.
//! All rows are equally high, so a place in the grid is a number of rows and nothing is measured.
//! What a section is called and how a row looks is the caller's.

public import PapoFFI

public enum EmojiSection: Hashable, Sendable {
    /// What the account uses most.
    case mostUsed
    /// Those of the server's own that the account chose.
    case favorites
    /// The server's own.
    case server
    case category(FfiEmojiCategory)
    /// What a search found, which has no heading.
    case found
}

public struct EmojiRows: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public struct ID: Hashable, Sendable {
            let section: EmojiSection
            /// Its place in the section, from 0.
            let number: Int
        }

        public let id: ID
        /// Empty in a heading.
        public let emoji: [FfiReactionEmoji]

        public var section: EmojiSection { id.section }
    }

    public static let columns = 8

    public private(set) var rows: [Row] = []
    /// Those that have something in them, from the top.
    public private(set) var sections: [EmojiSection] = []
    /// The row that each section starts with.
    private var starts: [Int] = []

    /// Adds a section at the end. One without emoji stays out.
    mutating func append(_ emoji: [FfiReactionEmoji], as section: EmojiSection) {
        guard !emoji.isEmpty else { return }
        sections.append(section)
        starts.append(rows.count)
        var parts = stride(from: 0, to: emoji.count, by: Self.columns).map { start in
            Array(emoji[start..<min(start + Self.columns, emoji.count)])
        }
        if section != .found { parts.insert([], at: 0) }
        for (number, part) in parts.enumerated() {
            rows.append(Row(id: Row.ID(section: section, number: number), emoji: part))
        }
    }

    /// The number of the row that a section starts with; nil when it is not there.
    public func start(of section: EmojiSection) -> Int? {
        sections.firstIndex(of: section).map { starts[$0] }
    }

    /// The section that a row belongs to. Past either end it is the nearest one; nil when there is
    /// nothing at all.
    public func section(atRow row: Int) -> EmojiSection? {
        let index = starts.lastIndex { $0 <= row } ?? sections.indices.first
        return index.map { sections[$0] }
    }
}
