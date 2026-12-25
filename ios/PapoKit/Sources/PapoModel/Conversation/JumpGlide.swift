//! How the list glides to where a jump leads, instead of being there at once: over how much of the way
//! and for how long. A long way loses its beginning, because the list knows how high its rows are only
//! near the places that it was at.

/// Its lengths are in points and count down the list.
public struct JumpGlide: Equatable, Sendable {
    /// How far before the target it begins. Below zero when it goes up, to an earlier message.
    public let length: Double
    public let seconds: Double

    private static let shortest = 0.3
    private static let longest = 0.8
    /// So many go by in the shortest time. More take longer.
    private static let rowsInShortest = 25.0

    /// `way` is how far down from here the target is, `rows` how many rows are on it, and `screen` how
    /// much of the list shows at once. Nil when the list is there already.
    public init?(way: Double, rows: Int, screen: Double) {
        guard abs(way) >= 1, screen >= 1 else { return nil }
        length = min(max(way, -screen), screen)
        seconds = min(max(Double(rows) / Self.rowsInShortest, 1) * Self.shortest, Self.longest)
    }

    /// How much of `length` is still to come so many seconds after the beginning. It is fast at first
    /// and slows down towards the target.
    public func ahead(after elapsed: Double) -> Double {
        let left = 1 - min(max(elapsed / seconds, 0), 1)
        return length * left * left * left
    }
}
