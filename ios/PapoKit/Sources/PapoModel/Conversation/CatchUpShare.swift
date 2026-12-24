//! How much of the skipped messages is left, as the rim of the hourglass shows it: against the most
//! there were at once on this visit.

struct CatchUpShare: Equatable {
    /// From 0 to 1. Nil while nobody knows how many there are.
    private(set) var left: Double?

    private var most = 0

    /// `marks` are nil while the window has drawn nothing, which says nothing new.
    mutating func update(isBehind: Bool, _ marks: CatchUpMarks?) {
        guard isBehind else {
            self = CatchUpShare()
            return
        }
        guard let marks else { return }
        guard let remaining = marks.remaining else {
            left = nil
            return
        }
        most = max(most, remaining)
        left = most == 0 ? nil : Double(remaining) / Double(most)
    }
}
