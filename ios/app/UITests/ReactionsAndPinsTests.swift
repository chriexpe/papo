//! What a person does with a message besides answering it: they react in the menu of a hold and take
//! that back on the reaction, look who else reacted, and pin the message. Then they open the pinned
//! messages and go to one that is far back.

import XCTest

@MainActor final class ReactionsAndPinsTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAMessageIsReactedToAndPinnedAndAnOlderPinIsFound() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let early = try await server.keepPins()

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))
        let beginning = try await server.receiveMessage(reactedWith: "🎉")
        let newest = message(beginning)
        try see("message that two reacted to", reaction("🎉, 2"))
        expectAboveTheField(reaction("🎉, 2"))

        reactAndTakeItBack(on: newest)
        try joinThoseWhoReacted(to: newest)
        try await seeSomebodyType(at: server)

        try pinNewest(newest)
        named("pins").tap()
        try see("pinned messages", pinned(beginning))
        try see("pinned long ago", pinned(early))
        pinned(early).tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
        try see("at the message pinned long ago", message(early))
    }

    /// What the menu failed to do ends nothing: the rest of the journey does not need it.
    private func reactAndTakeItBack(on message: XCUIElement) {
        let choice = named("👍")
        // On a wide iPhone the middle of these words is a link.
        let beginning = CGVector(dx: 0.1, dy: 0.15)
        guard hold(message, at: beginning, for: choice) else {
            return XCTFail("the menu has reactions")
        }
        keep("menu of a hold")
        choice.tap()
        let own = reaction("👍, 1, including you")
        guard own.waitForExistence(timeout: patience) else {
            keep("instead of the own reaction")
            return XCTFail("the reaction shows")
        }
        expectAboveTheField(own)
        keep("reacted in the menu")
        own.tap()
        XCTAssert(own.waitForNonExistence(timeout: patience), "the reaction goes with a tap")
        keep("own reaction taken back")
    }

    private func joinThoseWhoReacted(to message: XCUIElement) throws {
        openReactors(holding: reaction("🎉, 2"), under: message)
        try see("who reacted", named("reactor"))
        named("reactors-own").tap()
        try see("joined those who reacted", named("reactor", labelled: "You"))
        named("panel-close").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
        try see("three reacted", reaction("🎉, 3, including you"))
    }

    /// Holds a reaction until who reacted is there. When that never comes, the message's menu opens
    /// it, so that there are pictures of the rest.
    private func openReactors(holding reaction: XCUIElement, under message: XCUIElement) {
        let panel = named("panel-close")
        let item = app.buttons["View reactions"]
        for attempt in 1...3 where !panel.exists && !item.exists {
            reaction.press(forDuration: 1)
            if panel.waitForExistence(timeout: 10) { return }
            keep("no panel after hold \(attempt)")
        }
        XCTFail("a hold on a reaction opens who reacted")
        XCTAssert(item.exists || hold(message, for: item), "the menu opens instead")
        item.tap()
    }

    /// Nobody can touch the line that says so, only see it. It goes by itself after ten seconds,
    /// which can be sooner than a busy Mac looks.
    private func seeSomebodyType(at server: LoopbackServer) async throws {
        let line = named("typing")
        var hasSeenIt = false
        for _ in 1...3 where !hasSeenIt {
            try await server.setTyping(true)
            hasSeenIt = line.waitForExistence(timeout: 10)
        }
        keep("somebody types")
        XCTAssert(hasSeenIt, "the line says that somebody types")
        expectAbove(line, reaction("🎉, 3, including you"))
        try await server.setTyping(false)
        XCTAssert(line.waitForNonExistence(timeout: patience), "the line goes")
    }

    /// The messages move up for the line. When it has gone already, the picture has to tell.
    private func expectAbove(_ line: XCUIElement, _ lowest: XCUIElement) {
        let end = lowest.frame.maxY
        guard let top = try? line.snapshot().frame.minY else { return }
        XCTAssertLessThanOrEqual(end, top, "the newest message ends above the line")
    }

    /// Pins in the menu behind the three dots, which another part of iOS draws than the one of a hold.
    /// The newest message came long after the others and so has dots of its own, the lowest ones.
    private func pinNewest(_ message: XCUIElement) throws {
        let choice = app.buttons["Pin"]
        let dots = app.descendants(matching: .any).matching(identifier: "message-actions")
            .allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }
        dots?.tap()
        if choice.waitForExistence(timeout: 10) {
            keep("menu behind the three dots")
            choice.tap()
        } else {
            keep("no menu behind the three dots")
            XCTFail("the three dots open the menu")
            try choose("Pin", in: "menu of a hold instead", of: message)
        }
        // The news of it lies over the title for a moment, and over the button of the pins.
        _ = named("outcome").waitForExistence(timeout: 10)
        keep("message pinned")
        XCTAssert(named("outcome").waitForNonExistence(timeout: patience), "the news goes away")
    }

    /// The one under a message that VoiceOver calls this.
    private func reaction(_ name: String) -> XCUIElement { named("reaction", labelled: name) }

    /// The card of a message in the panel, by how the message begins.
    private func pinned(_ beginning: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pinned-message")
            .matching(NSPredicate(format: "label CONTAINS %@", beginning)).firstMatch
    }

    private func named(_ identifier: String, labelled label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }
}
