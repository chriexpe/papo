//! Someone who wants to know who the others are: they open a profile from a name in a message, write
//! to that person, and find people from every other place that shows them.

import XCTest

@MainActor final class PeopleTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAProfileOpensFromEveryPlaceThatShowsAPerson() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.receiveDirectMessages()
        try await server.introducePeople()

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        let mention = message("@" + LoopbackServer.introduced)
        try see("message that names someone", mention)
        // The name is at the beginning of the line.
        tap(mention, right: 40, down: 11)
        try see("profile from a mention", named("message-person"))

        named("message-person").tap()
        XCTAssert(named("profile").waitForNonExistence(timeout: patience), "the panel closes")
        // The page before this one has authors too, and may still show for a moment.
        try see("direct conversation from a profile", message(LoopbackServer.firstDirectMessage))
        // The name listens to a tap only: a hold is for the message, wherever it begins.
        try choose("Copy text", in: "menu from holding a name", of: named("author"))
        tap(named("author"), right: 20, down: 10)
        try see("profile from the name beside a message", named("copy-username"))
        XCTAssertFalse(named("message-person").exists, "their conversation is open already")
        named("copy-username").tap()
        keep("username copied")
        closePanel()
        tap(named("author"), right: -34, down: 22)
        try see("profile from the picture beside a message", named("copy-username"))
        closePanel()

        named("people").tap()
        try see("people", named("person-row"))
        named("person-row").tap()
        try see("person inside the panel", named("copy-username"))
        // The first button of the panel's bar is iOS's own way back.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        try see("people again", named("person-row"))
        closePanel()

        named("back").tap()
        try see("channel again", mention)
        named("back").tap()
        let direct = app.tabBars.firstMatch.buttons["Direct"]
        try see("channels again", direct)
        direct.tap()
        try see("direct", named("direct-row"))
        tap(named("direct-row"), right: 34, down: 28)
        try see("profile from the picture in Direct", named("message-person"))
    }

    /// Touches a place that has no element of its own, in points from the upper left corner of
    /// `element`.
    private func tap(_ element: XCUIElement, right: CGFloat, down: CGFloat) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: right, dy: down)).tap()
    }

    private func closePanel() {
        named("panel-close").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
    }
}
