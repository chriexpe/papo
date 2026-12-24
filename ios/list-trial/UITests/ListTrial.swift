//! Runs each scenario of the trial in a launch of its own, makes the gestures that it needs, and
//! holds the app's own measurements against what the message list has to do. The table of each
//! moment is kept as an attachment, also when everything passed.

import XCTest

@MainActor final class ListTrial: XCTestCase {
    private let app = XCUIApplication()
    /// Apple counts this in pixels. It is fast enough if that means points, and if it does not.
    private let flingSpeed: XCUIGestureVelocity = 4_500
    /// The mean height of the invented messages, in points. Half of them are half as high, and some
    /// four times.
    private let evenGuess = 120

    nonisolated override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - The three questions

    func testOpensAtTheNewestMessage() throws {
        expectStill(try open("newest"))
    }

    func testOpensAtASavedPlace() throws {
        expectStill(try open("saved"))
    }

    /// The list once crashed at the last rows of a long history, and only there.
    func testOpensAtASavedPlaceFarDown() throws {
        expectStill(try open("savedLate"))
    }

    func testOlderMessagesComeInDuringAFling() throws {
        try olderMessagesComeInDuringAFling()
    }

    // MARK: - What goes along with them

    /// If the long history fails and this passes, the number of messages is what is wrong.
    func testOpensAShortHistory() throws {
        expectStill(try open("short"))
    }

    /// From a saved place down, no row has been measured yet.
    func testFlingThroughUnseenRows() throws {
        try flingThroughUnseenRows("unseen")
    }

    // The same three with one guess for every row. If these fail and the ones above pass, the list
    // only holds still as long as an app can tell a row's height from its message.

    func testOpensAtASavedPlaceWithoutGoodGuesses() throws {
        expectStill(try open("saved", evenGuess: evenGuess))
    }

    func testOlderMessagesComeInDuringAFlingWithoutGoodGuesses() throws {
        try olderMessagesComeInDuringAFling(evenGuess: evenGuess)
    }

    func testFlingThroughUnseenRowsWithoutGoodGuesses() throws {
        try flingThroughUnseenRows("unseen", evenGuess: evenGuess)
    }

    /// After a frame that comes late, new rows are measured in the middle of the screen.
    func testFlingOverAStallWithoutGoodGuesses() throws {
        try flingThroughUnseenRows("stall", evenGuess: evenGuess)
    }

    func testKeyboardAtTheNewestMessage() throws {
        try keyboardOpensAndCloses("keyboard")
    }

    func testKeyboardWhileReading() throws {
        try keyboardOpensAndCloses("keyboardReading")
    }

    func testDraftGrowsAndIsSent() throws {
        _ = try open("draft")
        for lines in [2.0, -2.0] {
            let draft = try step()
            expectInPlace(draft)
            XCTAssertEqual(
                draft["composer went up by"], lines * 21, accuracy: 6, "two lines of text")
            // It does not glide, so a frame's delay shows as a flicker.
            XCTAssertLessThanOrEqual(
                draft["furthest out in its own frame"], 1, "rows and composer move together")
        }
    }

    func testRowsAboveTheScreenGetTaller() throws {
        _ = try open("cards")
        let taller = try step()
        expectStill(taller)
        XCTAssertEqual(
            taller["content grew by"], 104, accuracy: 2, "the row above the screen got its card")
        let back = try step { drag(by: 400) }
        expectInPlace(back)
        XCTAssertLessThanOrEqual(
            back["oldest row shown"], taller["upper card at"], "the row above it came back")
    }

    func testMessageArrivesAtTheEnd() throws {
        _ = try open("arrival")
        let arrival = try step()
        expectInPlace(arrival)
        XCTAssertEqual(arrival["messages added"], 1)
        expectGlide(arrival)
        XCTAssertGreaterThan(arrival["ms on the way"], 150, "the list glides to it")
    }

    /// The last message is still half on the screen, which is where ChatLayout would follow.
    func testMessageArrivesWhileReading() throws {
        _ = try open("arrivalReading")
        expectInPlace(try step { drag(by: 130) })
        let arrival = try step()
        expectStill(arrival)
        XCTAssertEqual(arrival["messages added"], 1)
    }

    func testJumpsFarAndBack() throws {
        _ = try open("jump")
        expectStill(try step())
        expectStill(try step())
    }

    func testMessageArrivesUnderAnOpenMenu() throws {
        _ = try open("menu")
        app.buttons["Step"].tap()
        app.staticTexts["#9998"].press(forDuration: 1)
        // The app adds the message once the menu is open, and closes the menu after a rest.
        let arrival = try table(2)
        XCTAssertEqual(arrival["messages added"], 1)
        XCTAssertGreaterThanOrEqual(
            arrival["frames under a menu"], 60, "the menu stays open when a message arrives")
        XCTAssertEqual(arrival["out of place"], 0, "no row moves under the menu, or when it closes")
        XCTAssertEqual(arrival["not shown"], 0)
        XCTAssertEqual(arrival["rows of a wrong height"], 0)
    }

    // MARK: - What several of them share

    private func olderMessagesComeInDuringAFling(evenGuess: Int? = nil) throws {
        _ = try open("older", evenGuess: evenGuess)
        let fling = try step { app.swipeDown(velocity: flingSpeed) }
        expectInPlace(fling)
        expectWholeFling(fling)
        XCTAssertGreaterThan(
            fling["room above at the insert"], 0, "the insert came before the list's edge")
        XCTAssertEqual(fling["messages added"], 100, "the older messages went in")
        XCTAssertLessThan(fling["oldest row shown"], 0, "the fling went on into them")
        XCTAssertLessThanOrEqual(
            abs(fling["insert moved the rows by"]), 1, "going in, they moved nothing")
    }

    private func flingThroughUnseenRows(_ scenario: String, evenGuess: Int? = nil) throws {
        _ = try open(scenario, evenGuess: evenGuess)
        let fling = try step { app.swipeUp(velocity: flingSpeed) }
        expectInPlace(fling)
        expectWholeFling(fling)
    }

    private func keyboardOpensAndCloses(_ scenario: String) throws {
        _ = try open(scenario)
        // Often the Simulator stands still while a keyboard comes. One time has to show its way.
        var seenOpening = 0.0
        var seenClosing = 0.0
        for _ in 0..<4 where seenOpening == 0 || seenClosing == 0 {
            let opening = try step { app.descendants(matching: .any)["message"].firstMatch.tap() }
            expectInPlace(opening)
            XCTAssertGreaterThan(opening["composer went up by"], 200, "the keyboard opened")
            seenOpening += opening["frames on the way"]
            let closing = try step()
            expectInPlace(closing)
            XCTAssertLessThan(closing["composer went up by"], -200, "the keyboard closed")
            seenClosing += closing["frames on the way"]
        }
        XCTAssertGreaterThan(seenOpening, 0, "it opened in one jump")
        XCTAssertGreaterThan(seenClosing, 0, "it closed in one jump")
    }

    // MARK: - What a table has to say

    /// Every frame shows the list where the moment's rule wants it, with rows from bar to bar.
    private func expectInPlace(_ table: Table, line: UInt = #line) {
        let moment = table.moment
        XCTAssertGreaterThan(table["frames"], 30, "\(moment): it was measured", line: line)
        XCTAssertEqual(table["out of place"], 0, "\(moment): frames out of place", line: line)
        XCTAssertEqual(table["not shown"], 0, "\(moment): frames without the message", line: line)
        XCTAssertEqual(
            table["too slow to judge"], 0, "\(moment): frames that came too late to tell",
            line: line)
        XCTAssertLessThanOrEqual(
            abs(table["ended off by"]), 1, "\(moment): where it ended", line: line)
        XCTAssertLessThanOrEqual(
            table["empty strip"], 1, "\(moment): a gap in the list", line: line)
        XCTAssertLessThanOrEqual(table["overlap"], 1, "\(moment): rows over rows", line: line)
        XCTAssertEqual(
            table["rows of a wrong height"], 0, "\(moment): rows not as high as their message",
            line: line)
    }

    /// And the message that the eye is on does not move at all.
    private func expectStill(_ table: Table, line: UInt = #line) {
        expectInPlace(table, line: line)
        XCTAssertLessThanOrEqual(
            table["largest step"], 1, "\(table.moment): from one frame to the next", line: line)
    }

    /// It was seen on its way, and not only at both ends.
    private func expectGlide(_ table: Table, line: UInt = #line) {
        XCTAssertGreaterThan(
            table["frames on the way"], 0, "\(table.moment): it moved in one jump", line: line)
    }

    /// Nothing stops the list or pushes it on: from the finger to its rest, it goes as far as a
    /// fling of that speed does.
    private func expectWholeFling(_ table: Table, line: UInt = #line) {
        XCTAssertGreaterThan(table["finger let go at"], 1_000, "it was a fling", line: line)
        let due = table["fling is due to go on for"]
        XCTAssertGreaterThan(
            table["went on for at most"], due * 0.8, "the fling goes on to its end", line: line)
        XCTAssertLessThan(
            table["went on for at least"], due * 1.2, "the fling gets no push", line: line)
    }

    // MARK: - Running a scenario

    /// Launches the app for one scenario, opens the list, and returns how that went.
    private func open(_ scenario: String, evenGuess: Int? = nil) throws -> Table {
        app.launchEnvironment["SCENARIO"] = scenario
        app.launchEnvironment["EVEN_GUESS"] = evenGuess.map { "\($0)" }
        app.launch()
        app.buttons["Open"].tap()
        return try table(1)
    }

    /// Lets the app measure the next moment, with what the finger has to do in it.
    private func step(_ gesture: () -> Void = {}) throws -> Table {
        let before = Int(judged.label) ?? 0
        app.buttons["Step"].tap()
        gesture()
        return try table(before + 1)
    }

    /// Waits for that many judged moments and keeps the table of the last one.
    private func table(_ count: Int) throws -> Table {
        XCTAssert(judged.waitForExistence(timeout: 30), "the list's page is open")
        XCTAssert(
            judged.wait(for: \.label, toEqual: "\(count)", timeout: 60),
            "moment \(count) comes to rest")
        let table = Table(text: try XCTUnwrap(judged.value as? String))
        let attachment = XCTAttachment(string: table.text)
        attachment.name = table.moment
        attachment.lifetime = .keepAlways
        add(attachment)
        return table
    }

    private var judged: XCUIElement { app.staticTexts["judged"] }

    /// Slowly, and with a rest at the end, so that no fling comes of it.
    private func drag(by distance: CGFloat) {
        let start = point(0.5, 0.35)
        start.press(
            forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: distance)),
            withVelocity: 300, thenHoldForDuration: 0.3)
    }

    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }
}

/// The app's `name: value` lines.
private struct Table {
    let text: String

    var moment: String { value(of: "moment") ?? "?" }

    /// Not a number when the line is missing, which no comparison accepts.
    subscript(name: String) -> Double { value(of: name).flatMap(Double.init) ?? .nan }

    private func value(of name: String) -> String? {
        let line = text.split(separator: "\n").first { $0.hasPrefix(name + ": ") }
        return line.map { String($0.dropFirst(name.count + 2)) }
    }
}
