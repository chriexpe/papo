//! Someone who expects Papo to work as an iPhone does: they swipe channels to read and mute them,
//! search everything from the button beside the tabs, and move a server to another place.

import XCTest

@MainActor final class WaysTests: Journey {
    private static let first = "boundary-channel-0000"
    private static let second = "boundary-channel-0001"

    /// Needs a device on which the app has saved nothing yet.
    func testChannelsAreSwipedEverythingIsSearchedAndAServerIsMoved() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", row("channel-row", saying: Self.first, "Unread"))
        expectTheirPlaces()
        try readBySwiping()
        try muteBySwipingAndUnmuteInTheMenu()
        try await searchFromAnotherTab(at: server)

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

    /// As in the other places, although a list draws them. Its rows reach from edge to edge.
    private func expectTheirPlaces() {
        let (first, second) = (channel(Self.first), channel(Self.second))
        XCTAssertEqual(
            first.frame.maxY, second.frame.minY, accuracy: 1, "nothing is between two rows")
        let icon = first.images.firstMatch.frame
        XCTAssertEqual(icon.midX, app.frame.minX + 42, accuracy: 1, "the row begins at its margin")
        XCTAssert(row("channel-row", saying: "Voice channel").exists, "a voice channel says so")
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

    /// What to look at in the pictures, on iOS 26 and on 27: the search is a round button beside the
    /// other tabs and none of them. Its field is right over the keyboard with the first tap, and not
    /// at the top. The title is as high as in the other places. A conversation has neither tabs nor
    /// field, and after the way back both are where they were.
    private func searchFromAnotherTab(at server: LoopbackServer) async throws {
        try await server.receiveDirectMessages()
        let beginning = try await server.leaveSomethingToFind()
        // Not Direct: the way back from there has to work before anybody saw its first screen.
        app.tabBars.firstMatch.buttons["Activity"].tap()
        try see("activity", app.buttons["Mentions"])
        app.buttons["Search"].firstMatch.tap()
        let field = app.searchFields.firstMatch
        try see("search of all places", field)
        XCTAssert(named("search-reach").exists, "the search says where it looks")
        write("0001", in: field)

        // The one word is in the names of both, and the server finds something for every word.
        let person = row("found-person", saying: "member-00001")
        try see("channel found", row("found-channel", saying: Self.second))
        XCTAssertGreaterThan(
            field.frame.minY, app.frame.height / 3, "the field is not at the top of the screen")
        try see("person found", person)
        person.swipeUp()
        XCTAssert(
            app.keyboards.firstMatch.waitForNonExistence(timeout: patience),
            "scrolling makes room for what was found")
        let found = row("search-result", saying: beginning)
        try see("message found", found)

        found.tap()
        try see("message that was found", message(beginning))
        named("back").tap()
        try expectTheSearch(field, after: "a message")
        person.tap()
        try see("conversation with the person that was found", named("message"))
        swipeBack()
        try expectTheSearch(field, after: "a person")
        field.tap()
        XCTAssert(
            app.keyboards.firstMatch.waitForExistence(timeout: patience), "the search goes on")
        try leaveTheSearch()
        try goThereAndBackWithoutTheSearch()
    }

    /// What the search found lay over this place. Its own pages open and go back as if that never was.
    private func goThereAndBackWithoutTheSearch() throws {
        app.tabBars.firstMatch.buttons["Direct"].tap()
        let other = row("direct-row", saying: "member-00002")
        try see("direct after the search", other)
        other.tap()
        try see("the other conversation", named("message"))
        swipeBack()
        try see("direct again", other)
    }

    private func expectTheSearch(_ field: XCUIElement, after result: String) throws {
        try see("search again after " + result, row("found-person", saying: "member-00001"))
        XCTAssertEqual(field.value as? String, "0001", "the words are still there")
        // iOS 26 opens the field at the top there, with the keyboard, whatever the app asks for.
        guard #available(iOS 27, *) else { return }
        expect("the field is where it was") { field.frame.minY > app.frame.height / 3 }
        expect("the keyboard covers nothing") { !app.keyboards.firstMatch.exists }
    }

    /// Apple says neither what the way out is called nor whether it is there without the keyboard. The
    /// tab that showed before leads out as well, and which one iOS takes for that is not said either.
    private func leaveTheSearch() throws {
        let tabs = app.tabBars.firstMatch.buttons
        let ways = [
            app.buttons["Close"], app.buttons["Cancel"], tabs["Direct"], tabs["Activity"],
        ]
        ways.first { $0.exists && $0.isHittable }?.tap()
        try see("tabs after the search", tabs["Servers"])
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

    /// Drags a finger sideways over an element, between two parts of its width, slowly enough that only
    /// the way counts.
    private func swipe(_ element: XCUIElement, from start: CGFloat, to end: CGFloat) {
        element.coordinate(withNormalizedOffset: CGVector(dx: start, dy: 0.5)).press(
            forDuration: 0.05,
            thenDragTo: element.coordinate(withNormalizedOffset: CGVector(dx: end, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.1)
    }

    /// At speed: iOS takes a page back that somebody only pulled halfway and let go of. A busy Mac can let
    /// go halfway all the same.
    private func swipeBack() {
        let page = named("message")
        for _ in 1...2 where page.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(
                forDuration: 0.05,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)),
                withVelocity: .fast, thenHoldForDuration: 0)
            _ = page.waitForNonExistence(timeout: 10)
        }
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
