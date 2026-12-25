//! Which rows of a drawn image are on screen, and which of its messages show well enough to count as
//! read. The list knows where its rows lie; this judges them.

/// Where the list has a row, in points down from anywhere that is the same for all of them.
public struct RowPlace: Sendable {
    let index: Int
    let id: TimelineRowID
    let top: Double
    let bottom: Double

    /// `index` counts the rows of the image from the oldest.
    public init(index: Int, id: TimelineRowID, top: Double, bottom: Double) {
        self.index = index
        self.id = id
        self.top = top
        self.bottom = bottom
    }
}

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

    /// `places` go from top to bottom and hold at least the rows that show. `visible` is counted as
    /// they are. `above` and `below` are how much of its upper and lower end something lies over: rows
    /// under that are on screen and cannot be read.
    public init(
        of places: [RowPlace], visible: Range<Double>, coveredAbove above: Double,
        coveredBelow below: Double
    ) {
        let end = max(visible.upperBound - below, visible.lowerBound)
        let readable = min(visible.lowerBound + above, end)..<end
        let halfOfScreen = 0.5 * (visible.upperBound - visible.lowerBound)
        var first: Int?
        var afterLast = 0
        var seen: [String] = []
        for place in places
        where place.bottom > visible.lowerBound && place.top < visible.upperBound
            && place.bottom > place.top
        {
            first = first ?? place.index
            afterLast = place.index + 1
            if case .message(let messageId) = place.id,
                Self.canBeRead(place.top..<place.bottom, in: readable, orFills: halfOfScreen)
            {
                seen.append(messageId)
            }
        }
        self.init(rows: (first ?? afterLast)..<afterLast, seen: seen)
    }

    /// Most of the message shows, or it is so long that what shows of it fills half the screen. Half
    /// of what is left free would not do: that can be a line or two.
    private static func canBeRead(
        _ row: Range<Double>, in readable: Range<Double>, orFills halfOfScreen: Double
    ) -> Bool {
        let shown = row.clamped(to: readable)
        let height = shown.upperBound - shown.lowerBound
        return height > 0
            && (height >= 0.6 * (row.upperBound - row.lowerBound) || height >= halfOfScreen)
    }
}
