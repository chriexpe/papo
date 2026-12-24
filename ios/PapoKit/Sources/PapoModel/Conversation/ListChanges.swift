//! What a list of rows has to do to show another image of its window. The list on screen carries it
//! out and keeps the reader's place; this only compares, and says in which order.

/// A row as the list draws it, with what the rows around it make of it.
public struct ListRow: Sendable {
    public let row: TimelineRow
    /// Whether the message goes on in the group of the one above, without its author again.
    public let continuesGroup: Bool
    /// Whether the "New messages" line stands above it.
    public let showsNewLine: Bool

    fileprivate func looksLike(_ other: ListRow) -> Bool {
        row.isUnchanged(since: other.row) && continuesGroup == other.continuesGroup
            && showsNewLine == other.showsNewLine
    }
}

extension [TimelineRow] {
    /// `newLine` is the message that the "New messages" line stands above.
    public func listRows(newLine: String?) -> [ListRow] {
        indices.map { index in
            ListRow(
                row: self[index],
                continuesGroup: continuesGroup(at: index, divider: newLine),
                showsNewLine: newLine != nil && self[index].message?.id == newLine)
        }
    }
}

/// A list can hold its place at only one row at a time, so the changes come in steps: first those
/// above the row that the reader keeps, then the others.
public struct ListChanges: Sendable {
    /// One batch of changes, either rows that look different or rows that go and come.
    public struct Step: Sendable {
        /// All rows once the step is done.
        public let rows: [ListRow]
        /// Rows that stay and look different.
        public fileprivate(set) var redrawn: [Int] = []
        /// Rows that go, counted before the step.
        public fileprivate(set) var removed: [Int] = []
        /// Rows that come, counted after the step.
        public fileprivate(set) var inserted: [Int] = []
        /// Whether all of it is above the row that the reader keeps. Otherwise none of it is.
        public let isAboveReader: Bool
        /// The row that the reader keeps, counted after the step.
        public let kept: Int

        /// Whether all it does is to add rows at the end.
        public var isArrival: Bool {
            redrawn.isEmpty && removed.isEmpty
                && inserted == Array(kept + 1..<rows.count) && !inserted.isEmpty
        }

        fileprivate var isEmpty: Bool {
            redrawn.isEmpty && removed.isEmpty && inserted.isEmpty
        }
    }

    /// In this order. A step in which nothing changes is left out.
    public let steps: [Step]

    /// The reader keeps the lowest row of `visible` that `after` still holds, or else the one closest
    /// above them. Nil when it holds none of these either, and the list has to be made anew.
    public init?(from before: [ListRow], to after: [ListRow], visible: Range<Int>) {
        let change = after.keys.difference(from: before.keys)
        let removed = change.removals.map(\.offset)
        let inserted = change.insertions.map(\.offset)
        // Pairs of the same row, before and after.
        let staying = Array(
            zip(before.indices.without(removed), after.indices.without(inserted)))
        guard let kept = staying.last(where: { $0.0 < visible.upperBound }) else { return nil }

        var redrawn = before
        var changed: [Int] = []
        for (old, new) in staying where !before[old].looksLike(after[new]) {
            redrawn[old] = after[new]
            changed.append(old)
        }
        let half = Array(after[...kept.1] + redrawn[(kept.0 + 1)...])
        let shift = kept.1 - kept.0

        let steps =
            Self.redrawing(changed, in: redrawn, kept: kept.0) + [
                Step(
                    rows: half, removed: removed.filter { $0 < kept.0 },
                    inserted: inserted.filter { $0 < kept.1 }, isAboveReader: true, kept: kept.1),
                Step(
                    rows: after, removed: removed.filter { $0 > kept.0 }.map { $0 + shift },
                    inserted: inserted.filter { $0 > kept.1 }, isAboveReader: false, kept: kept.1),
            ]
        self.steps = steps.filter { !$0.isEmpty }
    }

    /// Rows that stay as they are and need another height.
    public init(fitting indices: [Int], in rows: [ListRow], visible: Range<Int>) {
        let kept = max(visible.lowerBound, visible.upperBound - 1)
        steps = Self.redrawing(indices, in: rows, kept: kept).filter { !$0.isEmpty }
    }

    private static func redrawing(_ indices: [Int], in rows: [ListRow], kept: Int) -> [Step] {
        [
            Step(
                rows: rows, redrawn: indices.filter { $0 < kept }, isAboveReader: true, kept: kept),
            Step(
                rows: rows, redrawn: indices.filter { $0 >= kept }, isAboveReader: false,
                kept: kept),
        ]
    }
}

/// Tells rows apart. An ID can come twice, as that of a kind of row that this version does not know.
private struct RowKey: Hashable {
    let id: TimelineRowID
    /// How many rows above have the same ID.
    let repetition: Int
}

extension [ListRow] {
    fileprivate var keys: [RowKey] {
        var seen: [TimelineRowID: Int] = [:]
        return map { item in
            let repetition = seen[item.row.id, default: 0]
            seen[item.row.id] = repetition + 1
            return RowKey(id: item.row.id, repetition: repetition)
        }
    }
}

extension CollectionDifference.Change {
    fileprivate var offset: Int {
        switch self {
        case .insert(let offset, _, _), .remove(let offset, _, _): offset
        }
    }
}

extension Range<Int> {
    fileprivate func without(_ left: [Int]) -> [Int] {
        let left = Set(left)
        return filter { !left.contains($0) }
    }
}
