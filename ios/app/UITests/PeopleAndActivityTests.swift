//! Someone who catches up: they find out who a person is and write to them, and then go through
//! their notifications.

import XCTest

@MainActor final class PeopleAndActivityTests: Journey {
    private typealias Notice = LoopbackServer.Notice

    /// Needs a device on which the app has saved nothing yet.
    func testAPersonIsFoundAndNotificationsAreRead() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.receiveDirectMessages()
        try await server.introducePeople()
        try await server.notify()

        app.launch()
        try signIn(at: server)
        try findAPerson()

        let activity = app.tabBars.firstMatch.buttons["Activity"]
        try see("channels again", activity)
        activity.tap()
        try see("activity", row("activity-row", saying: Notice.mention))
        try await server.notify(alsoLate: true)
        try pullDown(toSee: Notice.late)
        try goThroughNotifications()
    }

    /// From a name in a message, and from the list of everyone to the conversation with them.
    private func findAPerson() throws {
        named("channel-row").tap()
        let mention = message("@" + LoopbackServer.introduced)
        try see("message that names someone", mention)
        // The name is at the beginning of the line.
        tap(mention, right: 40, down: 11)
        try see("profile from a mention", named("message-person"))
        closePanel()

        named("people").tap()
        let person = row("person-row", saying: LoopbackServer.introduced)
        try see("people", person)
        person.tap()
        try see("person inside the panel", named("message-person"))
        named("message-person").tap()
        XCTAssert(named("profile").waitForNonExistence(timeout: patience), "the panel closes")
        try see("direct conversation", message(LoopbackServer.firstDirectMessage))
        // The page before this one has an author too, somebody else, and may still show for a moment.
        tap(row("author", saying: LoopbackServer.introduced), right: 20, down: 10)
        try see("profile from the name beside a message", named("copy-username"))
        XCTAssertFalse(named("message-person").exists, "their conversation is open already")
        closePanel()

        named("back").tap()
        try see("channel again", mention)
        named("back").tap()
    }

    private func goThroughNotifications() throws {
        try see("two unread notifications", unread(Notice.direct))
        try choose(
            "Mark notification as read", in: "menu from holding a notification",
            of: unread(Notice.direct))
        expectRead(Notice.direct)

        let mention = row("activity-row", saying: Notice.mention)
        app.buttons["Mentions"].tap()
        XCTAssert(
            row("activity-row", saying: Notice.direct).waitForNonExistence(timeout: patience),
            "only mentions are left")
        try see("mentions", mention)
        app.buttons["All"].tap()

        try see("all again", unread(Notice.mention))
        mention.tap()
        try see("message of the notification", message(Notice.mention))
        XCTAssert(
            named("way-down").waitForExistence(timeout: patience),
            "the list is at the message, not at its end")
        named("back").tap()
        try see("activity, one opened", mention)
        expectRead(Notice.mention)

        try see("one unread notification", unread(Notice.late))
        let markAll = named("mark-all-read")
        markAll.tap()
        expectRead(Notice.late)
        // Another view stands in its place while the server marks them.
        XCTAssert(markAll.waitForExistence(timeout: patience), "the button is back")
        XCTAssert(
            markAll.wait(for: \.isEnabled, toEqual: false, timeout: patience),
            "nothing is left to mark")
        keep("activity, all read")
    }

    /// The first row of this kind that says all of `words`.
    private func row(_ identifier: String, saying words: String...) -> XCUIElement {
        let rows = app.descendants(matching: .any).matching(identifier: identifier)
        return words.reduce(rows) { rows, words in
            rows.matching(NSPredicate(format: "label CONTAINS %@", words))
        }.firstMatch
    }

    private func unread(_ words: String) -> XCUIElement {
        row("activity-row", saying: words, "Unread")
    }

    /// Of a row that was seen as unread before.
    private func expectRead(_ words: String) {
        XCTAssert(unread(words).waitForNonExistence(timeout: patience), "\(words) is read")
    }

    /// Pulls the list down until it has a notification that says `words`. A busy Mac can miss a drag,
    /// so there are three.
    private func pullDown(toSee words: String) throws {
        let new = row("activity-row", saying: words)
        for _ in 1...3 where !new.exists {
            let start = named("activity-row").coordinate(
                withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(
                forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 400)))
            _ = new.waitForExistence(timeout: 10)
        }
        try see("activity, pulled down", new)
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
