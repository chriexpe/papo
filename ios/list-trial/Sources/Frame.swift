//! One frame of the list as numbers: what the layout holds, and where things were last drawn.

import Foundation

/// In points. What was drawn is counted from the top of the window.
struct Frame {
    struct Row: Equatable {
        /// The message's number.
        let number: Int
        let top: CGFloat
        let bottom: CGFloat
    }

    /// The time that UIKit made this frame for, in seconds.
    var time: Double
    /// The list has been handed to the screen at least once.
    var isDrawn = false
    /// Every row that was drawn, from the top down.
    var rows: [Row] = []
    /// The lower edge of the title bar and the upper edge of the composer.
    var titleEnd: CGFloat = 0
    var composerStart: CGFloat = 0

    // The list's own numbers, which are those of the end while something is still on its way there.
    var offset: CGFloat = 0
    var contentHeight: CGFloat = 0
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var messageCount = 0
    var newest = 0
    /// How far the list's own layout moved the rows for this frame, down being positive.
    var movedByLayout: CGFloat = 0
    /// How far the finger that scrolls the list has gone since it began, down being positive. Nil
    /// when none does.
    var finger: CGFloat?
    var isDecelerating = false
    var isMenuOpen = false

    /// What moves the list.
    enum Drive { case nothing, finger, momentum }

    var drive: Drive { finger != nil ? .finger : isDecelerating ? .momentum : .nothing }

    /// Nothing moved from one to the other.
    func looksLike(_ other: Frame) -> Bool {
        isDrawn == other.isDrawn && rows == other.rows && offset == other.offset
            && titleEnd == other.titleEnd && composerStart == other.composerStart
    }

    func row(_ number: Int) -> Row? { rows.first { $0.number == number } }

    /// The message right above the composer that shows to its end: the one that the eye is on.
    var lowestWholeRow: Row? { rows.last { $0.bottom <= composerStart + Verdict.tolerance } }

    /// How far the rows moved since `old`, down being positive, seen on the one nearest the middle
    /// that both frames show. Nil when they share none.
    func movement(since old: Frame) -> CGFloat? {
        let middle = (titleEnd + composerStart) / 2
        let shared = rows.compactMap { new in old.row(new.number).map { (new: new, old: $0) } }
        let nearest = shared.min { a, b in
            abs(a.new.top + a.new.bottom - 2 * middle) < abs(b.new.top + b.new.bottom - 2 * middle)
        }
        return nearest.map { $0.new.top - $0.old.top }
    }

    func movement(of number: Int, since old: Frame) -> CGFloat? {
        guard let new = row(number), let old = old.row(number) else { return nil }
        return new.top - old.top
    }

    /// How far the list is from where a place wants it. Nil when that message is not drawn.
    func distance(from place: Place) -> CGFloat? {
        switch place {
        case .newest: row(newest).map { $0.bottom + Room.belowNewest - composerStart }
        case .message(let number, let below): row(number).map { $0.top - titleEnd - below }
        }
    }

    /// The largest strip between the two bars that no row covers, without the gap below the newest.
    var emptyStrip: CGFloat {
        var covered = titleEnd
        var largest: CGFloat = 0
        for row in rows {
            largest = max(largest, min(row.top, composerStart) - covered)
            covered = max(covered, row.bottom)
        }
        return max(largest, composerStart - Room.belowNewest - covered)
    }

    /// The most that two rows lie over each other.
    var overlap: CGFloat {
        zip(rows, rows.dropFirst()).map { $0.bottom - $1.top }.max().map { max(0, $0) } ?? 0
    }

    static let columns =
        "time,offset,content,topInset,bottomInset,titleEnd,composerStart,anchorTop,anchorBottom,"
        + "movedByLayout,finger,moved,firstRow,lastRow,messages,decelerating,menu"

    /// One line of the file that is kept beside the recording. `old` is the frame before.
    func line(anchor: Int, since old: Frame) -> String {
        let place = row(anchor)
        let numbers: [CGFloat?] = [
            offset, contentHeight, topInset, bottomInset, titleEnd, composerStart, place?.top,
            place?.bottom, movedByLayout, finger, movement(since: old),
        ]
        let counts: [Int?] = [
            rows.first?.number, rows.last?.number, messageCount, isDecelerating ? 1 : 0,
            isMenuOpen ? 1 : 0,
        ]
        var texts = [String(format: "%.4f", time)]
        texts += numbers.map { $0.map { String(format: "%.2f", Double($0)) } ?? "" }
        texts += counts.map { $0.map { "\($0)" } ?? "" }
        return texts.joined(separator: ",")
    }
}

/// What the design leaves free around the rows.
enum Room {
    static let belowNewest: CGFloat = 8
}
