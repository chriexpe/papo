//! Someone who puts their lists in order: they swipe channels to read and mute them, and move a server
//! to another place.

import XCTest

@MainActor final class SwipesAndServersTests: Journey {
    private static let first = "boundary-channel-0000"
    private static let second = "boundary-channel-0001"

    /// Needs a device on which the app has saved nothing yet.
    func testChannelsAreSwipedAndAServerIsMoved() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", row("channel-row", saying: Self.first, "Unread"))
        expectTheirPlaces()
        try readBySwiping()
        try muteBySwipingAndUnmuteInTheMenu()
        try muteInTheMenuAndUnmuteBySwiping()

        try addServer(at: server.otherAddress)
        let added = server.otherAddress.replacingOccurrences(of: "http://", with: "")
        try moveToTheTop(row("server-row", saying: added), over: serverRow(without: added))
        row("server-more", saying: added).tap()
        try see("options of the first server", app.buttons["Move down"])
        XCTAssertFalse(app.buttons["Move up"].exists, "nothing is above the first server")
        app.buttons["Move down"].tap()
        expect(serverRow(without: added), above: row("server-row", saying: added))
        keep("server moved down again")
    }

    /// As in the other places: eight points from the edges and nothing between two rows.
    private func expectTheirPlaces() {
        let (first, second) = (channel(Self.first).frame, channel(Self.second).frame)
        XCTAssertEqual(first.minX, app.frame.minX + 8, accuracy: 1, "the row begins at its margin")
        XCTAssertEqual(first.maxX, app.frame.maxX - 8, accuracy: 1, "the row ends at its margin")
        XCTAssertEqual(first.maxY, second.minY, accuracy: 1, "the rows touch each other")
    }

    private func readBySwiping() throws {
        swipe(channel(Self.first), from: 0.2, to: 0.5)
        try see("button behind a channel", app.buttons["Read"])
        app.buttons["Read"].tap()
        expectNothingUnread(in: Self.first)
        swipe(channel(Self.second), from: 0.2, to: 0.98)
        expectNothingUnread(in: Self.second)
        keep("channels read")
    }

    private func expectNothingUnread(in name: String) {
        XCTAssert(
            row("channel-row", saying: name, "Unread").waitForNonExistence(timeout: patience),
            "\(name) is read")
    }

    private func muteBySwipingAndUnmuteInTheMenu() throws {
        swipe(channel(Self.first), from: 0.8, to: 0.5)
        try see("button to mute a channel", app.buttons["Mute"])
        app.buttons["Mute"].tap()
        try see("lengths of a mute", app.buttons["1 hour"])
        app.buttons["1 hour"].tap()
        try see("muted channel", muted)

        // The line that says when it ends is a part of the name.
        let unmuting = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Unmute channel")
        ).firstMatch
        XCTAssert(hold(muted, for: unmuting), "the menu of a muted channel opens")
        try see("menu of a muted channel", unmuting)
        unmuting.tap()
        XCTAssert(muted.waitForNonExistence(timeout: patience), "the channel is not muted any more")
    }

    private func muteInTheMenuAndUnmuteBySwiping() throws {
        let muting = app.buttons["Mute for"]
        XCTAssert(hold(channel(Self.first), for: muting), "the menu of a channel opens")
        try see("menu of a channel", muting)
        muting.tap()
        try see("lengths in the menu", app.buttons["Always"])
        app.buttons["Always"].tap()
        try see("channel muted in the menu", muted)
        swipe(muted, from: 0.8, to: 0.5)
        try see("button to unmute a channel", app.buttons["Unmute"])
        app.buttons["Unmute"].tap()
        XCTAssert(muted.waitForNonExistence(timeout: patience), "a swipe unmutes at once")
        keep("channels after unmuting")
    }

    private func addServer(at address: String) throws {
        let servers = app.tabBars.firstMatch.buttons["Servers"]
        servers.tap()
        try see("one server", named("add-server"))
        named("add-server").tap()
        try see("form for another server", named("server-address"))
        write(address, in: named("server-address"))
        named("connect").tap()
        try see("nobody signed in at the other server", named("username"))
        // Unless a keyboard lies over it.
        try see("way back to the servers", servers)
        servers.tap()
        try see("two servers", named("add-server"))
    }

    private func moveToTheTop(_ moved: XCUIElement, over other: XCUIElement) throws {
        expect(other, above: moved)
        let goal = other.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.1))
        moved.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 1, thenDragTo: goal, withVelocity: .slow, thenHoldForDuration: 1)
        expect(moved, above: other)
        keep("server moved to the top")
    }

    private var muted: XCUIElement { row("channel-row", saying: Self.first, "Muted") }

    private func channel(_ name: String) -> XCUIElement { row("channel-row", saying: name) }

    /// The one that is signed in shows its people in place of its address.
    private func serverRow(without address: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "server-row")
            .matching(NSPredicate(format: "NOT label CONTAINS %@", address)).firstMatch
    }

    /// Drags a row sideways between two parts of its width, slowly enough that only the way counts.
    private func swipe(_ row: XCUIElement, from start: CGFloat, to end: CGFloat) {
        row.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.5)).press(
            forDuration: 0.05,
            thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    /// Rows take a moment to change places.
    private func expect(_ upper: XCUIElement, above lower: XCUIElement) {
        let end = Date.now.addingTimeInterval(10)
        while Date.now < end {
            if upper.frame.minY < lower.frame.minY { return }
            Thread.sleep(forTimeInterval: 0.5)
        }
        keep("servers in another order")
        XCTFail("one server is above the other")
    }
}
