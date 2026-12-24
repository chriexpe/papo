//! Measures where the conversation's list rests for each arrangement of the trial. It judges by the
//! frames on the screen, not by what the scroll view says of itself.

import XCTest

@MainActor final class ScrollTrialTests: XCTestCase {
    private let app = XCUIApplication()
    private var lines: [String] = []

    nonisolated override func setUp() {
        continueAfterFailure = true
    }

    func testControl() { walk("control") }
    func testOffset() { walk("offset") }
    func testClamp() { walk("clamp") }
    func testPrompt() { walk("prompt") }
    func testUntargeted() { walk("untargeted") }
    func testAnchored() { walk("anchored") }

    private func walk(_ trial: String) {
        app.launchEnvironment["LOOK_SCROLL"] = trial
        // The second launch logs what the scroll view says of itself, which can hide a fault.
        for round in 1...2 {
            app.launchEnvironment["LOOK_GEOMETRY"] = round == 2 ? "1" : nil
            app.launch()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'tonight'")).firstMatch.tap()
            // The picture comes first: asking for elements can itself move a lazy list.
            measure(trial, round, "pushed")

            field.tap()
            measure(trial, round, "keyboard")
            field.typeText("Bring the big pot, the lids, both ladles and the long spoon please")
            measure(trial, round, "grown")

            // A finger that goes down into the keyboard may take it along; each line says if it did.
            drag(from: 0.3, to: 0.95)
            tapIfThere("Go to the oldest unread message")
            measure(trial, round, "oldest")
            report(trial, round, "oldest-row", app.staticTexts["Tart or sorbet?"].frame.minY)
            tapIfThere("Latest messages")
            measure(trial, round, "newest")
            field.tap()
            measure(trial, round, "keyboard-again")

            // UIKit itself stops a finger's scroll at the true end, so this is the right distance.
            for _ in 1...2 { drag(from: 0.4, to: 0.2) }
            measure(trial, round, "finger")
        }
        let table = XCTAttachment(string: lines.joined(separator: "\n"))
        table.name = "\(trial)-distances"
        table.lifetime = .keepAlways
        add(table)
    }

    private func measure(_ trial: String, _ round: Int, _ stop: String) {
        rest(1.5)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "\(trial)-\(round)-\(stop)"
        picture.lifetime = .keepAlways
        add(picture)
        report(trial, round, stop, distance)
        rest(1)
        report(trial, round, stop + "-later", distance)
    }

    /// From the last message's text to the message field, whose top rises as the draft grows. The
    /// same at every stop where the list is at its end; more when it rests past it.
    private var distance: CGFloat {
        let last = app.staticTexts["Do we need the second burner?"].firstMatch
        guard last.exists else { return .nan }
        return field.frame.minY - last.frame.maxY
    }

    private func report(_ trial: String, _ round: Int, _ stop: String, _ points: CGFloat) {
        let keys = app.keyboards.firstMatch.exists ? "keyboard" : "no-keyboard"
        let line = "SCROLL \(trial) \(round) \(stop) \(points) \(keys)"
        print(line)
        lines.append(line)
    }

    private var field: XCUIElement { app.descendants(matching: .any)["message"].firstMatch }

    private func tapIfThere(_ name: String) {
        let button = app.buttons[name]
        if button.waitForExistence(timeout: 2) {
            button.tap()
        } else {
            XCTFail("no button named \(name)")
        }
    }

    private func drag(from start: CGFloat, to end: CGFloat) {
        let point = { (y: CGFloat) in
            self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y))
        }
        point(start).press(forDuration: 0.05, thenDragTo: point(end))
        rest(1)
    }

    private func rest(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }
}
