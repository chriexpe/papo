//! Which rows of a drawn image are on screen, and which of its messages show well enough to count as
//! read. The list measures its rows; this judges them.

/// What one drawing of the list shows of its rows.
public struct ShownRows: Equatable, Sendable {
    /// Every row of which something shows, counted from the oldest.
    public let rows: Range<Int>

    /// The server's messages among them that can be read, top to bottom.
    public let seen: [String]

    /// Nothing shows.
    public static let none = ShownRows(rows: 0..<0, seen: [])

    private init(rows: Range<Int>, seen: [String]) {
        self.rows = rows
        self.seen = seen
    }

    /// `visible` is counted from the top of the first row. `covered` is how much of its upper end
    /// something lies over: rows under that are on screen and cannot be read.
    public init(of rows: MeasuredRows, visible: Range<Double>, covered: Double) {
        let readable = min(visible.lowerBound + covered, visible.upperBound)..<visible.upperBound
        var first: Int?
        var end = 0
        var seen: [String] = []
        var rowTop = 0.0
        for (index, (id, height)) in zip(rows.ids, rows.heights).enumerated() {
            let rowBottom = rowTop + (height ?? 0)
            if rowBottom > visible.lowerBound, rowTop < visible.upperBound, rowBottom > rowTop {
                first = first ?? index
                end = index + 1
                if case .message(let messageId) = id,
                    Self.canBeRead(rowTop..<rowBottom, in: readable)
                {
                    seen.append(messageId)
                }
            }
            rowTop = rowBottom
        }
        self.init(rows: (first ?? end)..<end, seen: seen)
    }

    /// Most of the message shows, or it is so long that what shows of it fills half the screen.
    private static func canBeRead(_ row: Range<Double>, in readable: Range<Double>) -> Bool {
        let shown = row.clamped(to: readable)
        let height = shown.upperBound - shown.lowerBound
        return height > 0
            && (height >= 0.6 * (row.upperBound - row.lowerBound)
                || height >= 0.5 * (readable.upperBound - readable.lowerBound))
    }
}
