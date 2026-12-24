//! Runs the scenario that the UI test asked for, one moment at a time: waits for its cue, makes its
//! change, and has it judged once nothing has moved for a while.

import SwiftUI
import UIKit

@Observable final class Trial {
    let scenario: Scenario
    /// One height for every row that has not been on the screen, in points, instead of a guess from
    /// its message. A real chat has rows that are as hard to guess.
    @ObservationIgnored let evenGuess: CGFloat?
    /// Made at the start, so that the page does not wait for them.
    @ObservationIgnored let messages: [Message]
    /// How many moments have been judged. The opening is the first.
    private(set) var judged = 0
    /// What came out of the last one.
    private(set) var table = ""
    var draft = ""
    var isOpen = false

    @ObservationIgnored let probe = Probe()
    @ObservationIgnored weak var list: MessageListController? { didSet { probe.list = list } }
    @ObservationIgnored private var moment: Moment?
    /// When the cue came, by the frames' own time.
    @ObservationIgnored private var cuedSince: Double?
    /// The frame in which the cue was complete and the change was made.
    @ObservationIgnored private var changedAt: Int?
    @ObservationIgnored private var hasClosedMenu = false
    /// Lines for the table that no frame shows.
    @ObservationIgnored private var notes: [String] = []

    /// So long after the last movement a moment has ended. Longer than a page takes to come in.
    private static let restingFrames = 60

    init() {
        let environment = ProcessInfo.processInfo.environment
        let scenario = Scenario(rawValue: environment["SCENARIO"] ?? "") ?? .newest
        self.scenario = scenario
        evenGuess = environment["EVEN_GUESS"].flatMap(Double.init).map { CGFloat($0) }
        messages = (0..<scenario.messageCount).map(Message.init(number:))
    }

    /// Pushes the page. The probe runs before it, so that no frame of the page is missed.
    func open() {
        begin(Moment(name: "opening", rule: .still, place: scenario.opening, cue: .arrival))
        isOpen = true
    }

    /// The next moment. The test's finger may still have to do its part.
    func step() {
        guard moment == nil, judged > 0, judged <= scenario.moments.count else { return }
        begin(scenario.moments[judged - 1])
    }

    private func begin(_ moment: Moment) {
        self.moment = moment
        cuedSince = nil
        changedAt = nil
        hasClosedMenu = false
        notes = []
        list?.list.slowestLayout = 0
        probe.start { [weak self] in self?.afterFrame() }
    }

    private func afterFrame() {
        guard let moment, let now = probe.frames.last?.time else { return }
        if changedAt != nil {
            guard probe.restingFrames >= Self.restingFrames else { return }
            if moment.cue == .menu, !hasClosedMenu { return closeMenu() }
            return end(moment)
        }
        guard isThere(moment.cue) else {
            cuedSince = nil
            return
        }
        let start = cuedSince ?? now
        cuedSince = start
        if now - start >= moment.cue.seconds { makeChange() }
    }

    /// Part of the same moment, because the rows have to stay where they are for this too.
    private func closeMenu() {
        hasClosedMenu = true
        probe.expectMovement()
        list?.closeMenu()
    }

    private func isThere(_ cue: Cue) -> Bool {
        guard let list else { return false }
        return switch cue {
        case .nothing: true
        case .arrival: list.hasArrived
        // More than any draft adds.
        case .keyboard: list.rise > 200
        case .drag: list.isHeld
        case .fling: list.list.isDecelerating
        case .flingToOldest: list.list.isDecelerating && list.roomAbove < 500
        case .menu: list.isMenuOpen
        }
    }

    private func makeChange() {
        changedAt = probe.frames.count - 1
        probe.expectMovement()
        switch moment?.change {
        case nil: break
        case .go(let place): list?.go(to: place)
        case .insertOlder:
            guard let list else { break }
            notes.append("room above at the insert: \(list.roomAbove)")
            let start = CACurrentMediaTime()
            notes.append("insert moved the rows by: \(list.insertOlder())")
            notes.append("insert took in ms: \((CACurrentMediaTime() - start) * 1000)")
        case .append: list?.append()
        case .addCardsAbove:
            notes.append("upper card at: \(list?.addCardsAbove() ?? 0)")
        case .setDraft(let text): draft = text
        case .closeKeyboard:
            // Without `@FocusState`, which Apple lists as broken in these bars on iOS 26.1.
            list?.view.window?.endEditing(true)
        case .stall:
            // The fling then comes to several rows at once that nobody has measured.
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    private func end(_ moment: Moment) {
        probe.stop()
        self.moment = nil
        let verdict = Verdict(moment, frames: probe.frames, changedAt: changedAt ?? 0)
        if let list {
            notes.append("rows of a wrong height: \(list.wrongHeights)")
            notes.append("slowest layout in ms: \(list.list.slowestLayout * 1000)")
            notes.append("finger let go at: \(list.releaseSpeed)")
            notes.append("fling is due to go on for: \(list.flingDistance)")
        }
        do {
            // The script takes these files out of the Simulator.
            let guess = evenGuess == nil ? "" : "-even-guess"
            let file = "\(scenario.rawValue)\(guess)-\(judged)-\(moment.name).csv"
            try verdict.log.write(
                to: .documentsDirectory.appending(path: file), atomically: true, encoding: .utf8)
        } catch {
            notes.append("log: \(error.localizedDescription)")
        }
        table = ([verdict.table] + notes).joined(separator: "\n")
        judged += 1
    }
}
