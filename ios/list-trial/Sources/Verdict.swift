//! Judges the frames of one moment by its rule, and writes the table that the UI test reads. It
//! works on numbers alone, after the moment has ended.

import Foundation

struct Verdict {
    /// A row this close to its place is there: rounding to pixels takes up to half of it.
    static let tolerance: CGFloat = 1
    /// One frame of a screen that shows sixty in a second.
    private static let refresh = 1.0 / 60

    /// What one frame says.
    private enum Judgment {
        /// It is so many points from what the rule allows.
        case off(CGFloat)
        /// The row to judge by is not in it.
        case notShown
        /// It came so late that nobody can tell.
        case tooSlow
        /// A fling stood still in it, as if the frame before had been shown twice.
        case stalled

        var distance: CGFloat? {
            switch self {
            case .off(let distance): distance
            case .stalled: 0
            case .notShown, .tooSlow: nil
            }
        }
    }

    /// From one frame to the next.
    private struct Step {
        /// How far the rows moved, down being positive. Nil when the row to judge by was not shown.
        let distance: CGFloat?
        /// How far the finger went that had the rows on it all the while.
        let finger: CGFloat?
        /// What moved the list all the while. Nil in the step in which that changed.
        let drive: Frame.Drive?
        let seconds: Double
    }

    private let moment: Moment
    /// What was there when the moment began.
    private let before: Frame
    /// From the first frame that shows the list or, for a jump, from the jump.
    private let frames: [Frame]
    /// The frame after which the app made its change. The next one shows it.
    private let change: Int
    /// The message that the eye is on.
    private let anchor: Int
    private let steps: [Step]
    /// One for each frame.
    private let judgments: [Judgment]

    /// `all` holds at least one frame.
    init(_ moment: Moment, frames all: [Frame], changedAt change: Int) {
        let isJump = if case .go = moment.change { true } else { false }
        let judged = isJump ? all.dropFirst(change + 1) : all.drop { !$0.isDrawn }
        let frames = Array(judged)
        let anchor = Self.anchor(of: moment, in: frames)
        let steps = zip(frames, frames.dropFirst()).map { old, new in
            Step(
                distance: moment.rule == .unbroken
                    ? new.movement(since: old) : new.movement(of: anchor, since: old),
                finger: old.finger.flatMap { start in new.finger.map { $0 - start } },
                drive: old.drive == new.drive ? new.drive : nil,
                seconds: max(new.time - old.time, 0.001))
        }
        self.moment = moment
        self.before = all[0]
        self.frames = frames
        self.change = max(0, change - judged.startIndex)
        self.anchor = anchor
        self.steps = steps
        judgments =
            switch moment.rule {
            case .still: Self.still(frames, anchor: anchor, place: moment.place)
            case .withComposer: Self.withComposer(frames, anchor: anchor)
            case .oneWay: Self.oneWay(frames, anchor: anchor)
            case .unbroken: Self.unbroken(frames, steps: steps)
            }
    }

    private static func anchor(of moment: Moment, in frames: [Frame]) -> Int {
        guard let first = frames.first else { return 0 }
        return switch (moment.rule, moment.place) {
        case (.still, .newest): first.newest
        case (.still, .message(let number, _)): number
        default: first.lowestWholeRow?.number ?? first.newest
        }
    }

    // MARK: - The rules

    private static func still(_ frames: [Frame], anchor: Int, place: Place?) -> [Judgment] {
        frames.map { frame in
            let distance =
                place.map { frame.distance(from: $0) }
                ?? frame.movement(of: anchor, since: frames[0])
            return distance.map { .off(abs($0)) } ?? .notShown
        }
    }

    /// SwiftUI may draw the composer a frame before or after the list, which nobody sees in a
    /// movement. So a row is also right for a frame next to its own, but only for one that is not
    /// further away than on a screen that keeps up.
    private static func withComposer(_ frames: [Frame], anchor: Int) -> [Judgment] {
        frames.indices.map { index in
            guard
                let near = composerError(
                    in: frames, at: index, anchor: anchor, within: refresh * 1.2),
                let far = composerError(in: frames, at: index, anchor: anchor, within: .infinity)
            else { return .notShown }
            return near > tolerance && far <= tolerance ? .tooSlow : .off(near)
        }
    }

    /// How far a row is from where the composer wants it, going by that frame and by those of its
    /// two neighbours that are no more than so many seconds away.
    private static func composerError(
        in frames: [Frame], at index: Int, anchor: Int, within seconds: Double
    ) -> CGFloat? {
        guard let first = frames.first, let start = first.row(anchor),
            let row = frames[index].row(anchor)
        else { return nil }
        let gap = first.composerStart - start.bottom
        let places = frames[max(0, index - 1)...min(frames.count - 1, index + 1)]
            .filter { abs($0.time - frames[index].time) <= seconds }
            .map { $0.composerStart - gap }
        return max((places.min() ?? 0) - row.bottom, row.bottom - (places.max() ?? 0), 0)
    }

    private static func oneWay(_ frames: [Frame], anchor: Int) -> [Judgment] {
        let tops = frames.map { $0.row(anchor)?.top }
        guard let start = tops.first ?? nil, let end = tops.last ?? nil else {
            return frames.map { _ in .notShown }
        }
        let way: CGFloat = end < start ? -1 : 1
        var furthest = start
        return tops.map { top in
            guard let top else { return .notShown }
            let back = (furthest - top) * way
            let past = (top - end) * way
            if back < 0 { furthest = top }
            return .off(max(back, past, 0))
        }
    }

    /// The rows go where the finger goes, and a fling slows down as UIKit's do, up to its rest. What
    /// the list's own layout does may show in neither. That it reports itself, to the pixel, also
    /// where a stalled frame leaves the steps around it hard to judge.
    private static func unbroken(_ frames: [Frame], steps: [Step]) -> [Judgment] {
        guard !frames.isEmpty else { return [] }
        var stall = Stall()
        let judged = steps.indices.map { index -> Judgment in
            let step = steps[index]
            guard let distance = step.distance else { return lost(in: index, frames, steps) }
            let byLayout = abs(frames[index + 1].movedByLayout)
            if step.drive != .momentum { stall = Stall() }
            switch step.drive {
            case nil:
                // The rows follow a finger that comes or goes only partly.
                return .off(byLayout)
            case .nothing:
                return .off(max(byLayout, abs(distance)))
            case .finger:
                let finger = step.finger ?? 0
                return .off(max(byLayout, abs(distance - finger) - room(for: finger)))
            case .momentum:
                let ahead = steps[index...].prefix { $0.drive == .momentum }
                if let gap = ahead.firstIndex(where: { $0.distance == nil }) {
                    return lost(in: gap, frames, steps)
                }
                let way = ahead.reduce(0) { $0 + ($1.distance ?? 0) }
                // Apple does not say by which clock UIKit moves a fling. While the frames come in
                // time, that makes no difference. Around a late one, a step may be a refresh longer
                // or shorter.
                let isLate = steps[max(0, index - 1)...index].contains {
                    $0.seconds > refresh * 1.5
                }
                let gone = way < 0 ? -distance : distance
                let error = stall.error(
                    gone: gone, due: abs(way) * share(of: step.seconds),
                    aRefresh: abs(way) * share(of: refresh), isLate: isLate)
                if stall.isNow, byLayout <= tolerance { return .stalled }
                return .off(max(byLayout, error))
            }
        }
        return [.off(0)] + judged
    }

    /// The steps of one fling. On a slow machine the list now and then shows the same place in two
    /// frames, and then goes the way of both, or simply on from there. Nobody sees rows jump in that.
    private struct Stall {
        /// So many steps may make up for one.
        private static let catchingUp = 3
        /// The way that the last one left undone, in points.
        private var owed: CGFloat = 0
        private var stepsSince = catchingUp
        private(set) var isNow = false

        /// How far a step is from what a fling does, in points, all counted along its way.
        mutating func error(gone: CGFloat, due: CGFloat, aRefresh: CGFloat, isLate: Bool)
            -> CGFloat
        {
            let room = Verdict.room(for: due)
            isNow = abs(gone) <= Verdict.tolerance && due > room
            if isNow {
                owed += due
                stepsSince = 0
                return 0
            }
            guard stepsSince < Self.catchingUp else {
                return abs(gone - due) - room - (isLate ? aRefresh : 0)
            }
            stepsSince += 1
            let most = due + owed + room + aRefresh
            owed = max(0, owed + due - gone)
            return max(-gone, gone - most)
        }
    }

    /// What a step may differ by, in points. A line of text is about twenty.
    private static func room(for distance: CGFloat) -> CGFloat { 3 + abs(distance) * 0.05 }

    /// No row is in both frames of a step. On a slow machine a movement can take them all away at
    /// once. If it was not fast enough for that, the list lost its place.
    private static func lost(in index: Int, _ frames: [Frame], _ steps: [Step]) -> Judgment {
        let step = steps[index]
        var due: CGFloat = 0
        if let finger = step.finger {
            due = finger
        } else if let last = steps[..<index].last(where: { $0.distance != nil }) {
            due = (last.distance ?? 0) * CGFloat(step.seconds / last.seconds)
        }
        let strip = frames[index].composerStart - frames[index].titleEnd
        return abs(due) < strip ? .notShown : .tooSlow
    }

    /// How much of its way to the rest a fling covers in that time, whatever its speed. UIKit's
    /// normal one keeps 0.998 of its speed each millisecond, and so of its way.
    private static func share(of seconds: Double) -> CGFloat { 1 - pow(0.998, seconds * 1000) }

    // MARK: - The table

    /// One line for each number, `name: value`.
    var table: String {
        guard let first = frames.first, let last = frames.last else {
            return "moment: \(moment.name)\nframes: 0"
        }
        let distances = judgments.map(\.distance)
        let out = distances.indices.filter { (distances[$0] ?? 0) > Self.tolerance }
        let lost = distances.indices.filter { distances[$0] == nil }
        let tooSlow = judgments.count { if case .tooSlow = $0 { true } else { false } }
        let insets = Set(frames.map { ($0.bottomInset * 10).rounded() })
        var lines = [
            "moment: \(moment.name)",
            "frames: \(frames.count)",
            "out of place: \(out.count)",
            "not shown: \(lost.count - tooSlow)",
            "too slow to judge: \(tooSlow)",
            "stalled: \(judgments.count { if case .stalled = $0 { true } else { false } })",
            "furthest out: \(text(distances.compactMap(\.self).max()))",
            "ended off by: \(text(endedOffBy))",
            "largest step: \(text(steps.compactMap { $0.distance.map(abs) }.max()))",
            "empty strip: \(text(frames.map(\.emptyStrip).max()))",
            "overlap: \(text(frames.map(\.overlap).max()))",
            "messages added: \(last.messageCount - before.messageCount)",
            "content grew by: \(text(last.contentHeight - before.contentHeight))",
            "composer went up by: \(text(first.composerStart - last.composerStart))",
            "bottom insets seen: \(insets.count)",
            "oldest row shown: \(frames.compactMap { $0.rows.first?.number }.min() ?? 0)",
            "slowest frame in ms: \(text(steps.map { CGFloat($0.seconds * 1000) }.max()))",
            "frames under a menu: \(frames.dropFirst(change + 1).filter(\.isMenuOpen).count)",
        ]
        switch moment.rule {
        case .still: break
        case .withComposer:
            let strict = frames.indices.compactMap {
                Self.composerError(in: frames, at: $0, anchor: anchor, within: 0)
            }
            lines.append("furthest out in its own frame: \(text(strict.max()))")
            lines += glide(of: frames.map(\.composerStart))
        case .oneWay: lines += glide(of: frames.map { $0.row(anchor)?.top })
        case .unbroken:
            let byLayout = frames.dropFirst().map { abs($0.movedByLayout) }
            let fling = steps.filter { $0.drive == .momentum }.compactMap(\.distance).reduce(0, +)
            let start = steps.indices.first {
                steps[$0].drive == nil && frames[$0 + 1].drive == .momentum
            }
            let leaving = start.flatMap { steps[$0].distance } ?? 0
            lines.append("layout moved the rows by: \(text(byLayout.max()))")
            // The step in which the finger leaves may be its own or the fling's.
            lines.append("went on for at least: \(text(abs(fling)))")
            lines.append("went on for at most: \(text(abs(leaving + fling)))")
        }
        if !out.isEmpty || !lost.isEmpty {
            let places = out.prefix(8).map { "#\($0) by \(text(distances[$0]))" }
            lines.append("out in: \(places.joined(separator: ", "))")
            lines.append("lost in: \(lost.prefix(8).map { "#\($0)" }.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    /// Every judged frame, for the file beside the recording.
    var log: String {
        let lines = frames.indices.map { index in
            frames[index].line(anchor: anchor, since: frames[max(0, index - 1)])
        }
        return ([Frame.columns] + lines).joined(separator: "\n") + "\n"
    }

    private var endedOffBy: CGFloat? {
        if let place = moment.place { return frames.last?.distance(from: place) }
        switch moment.rule {
        case .still: return judgments.last?.distance
        case .withComposer:
            return Self.composerError(
                in: frames, at: frames.count - 1, anchor: anchor, within: 0)
        case .oneWay, .unbroken: return 0
        }
    }

    /// What tells a glide from a jump: how long it took, and in how many frames the thing was well
    /// between its two ends.
    private func glide(of places: [CGFloat?]) -> [String] {
        guard let start = places.first ?? nil, let end = places.last ?? nil, start != end,
            let first = places.firstIndex(where: { $0 != start }),
            let last = places.lastIndex(where: { $0 != end })
        else { return ["frames on the way: 0", "ms on the way: 0"] }
        let between = places.count { place in
            place.map { (0.2...0.8).contains(($0 - start) / (end - start)) } ?? false
        }
        let seconds = frames[last + 1].time - frames[first - 1].time
        return ["frames on the way: \(between)", "ms on the way: \(text(CGFloat(seconds * 1000)))"]
    }

    private func text(_ value: CGFloat?) -> String {
        value.map { String(format: "%.1f", Double($0)) } ?? "none"
    }
}
