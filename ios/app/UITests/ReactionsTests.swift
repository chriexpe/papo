//! What a person does with the reactions to a message: they join one with a tap, hold it to see who
//! reacted, take theirs back there, and react from both menus of the message.

import XCTest

@MainActor final class ReactionsTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAReactionIsJoinedAndTakenBackAndAnotherOneAdded() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))
        let newest = message(try await server.receiveMessage(reactedWith: "🎉"))
        try see("message that two reacted to", reaction("🎉, 2"))
        expectAboveTheField(reaction("🎉, 2"))

        reaction("🎉, 2").tap()
        let joined = reaction("🎉, 3, including you")
        try see("joined in with a tap", joined)

        openReactors(holding: joined, under: newest)
        try see("who reacted", person("You"))
        named("reactors-own").tap()
        XCTAssert(
            person("You").waitForNonExistence(timeout: patience), "the own reaction goes")
        keep("own reaction taken back")
        closePanel()
        try see("two reacted again", reaction("🎉, 2"))

        toggleThumb(in: "menu of a hold") { hold(newest, for: anyItem) }
        toggleThumb(in: "menu behind the three dots") {
            named("message-actions").tap()
            return anyItem.waitForExistence(timeout: patience)
        }

        try choose("View reactions", in: "menu of a message with reactions", of: newest)
        try see("who reacted, from the menu", named("reactors-emoji"))
        closePanel()
        keep("back in the conversation")
    }

    /// Something that every menu of a message has.
    private var anyItem: XCUIElement { app.buttons["Copy ID"] }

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

    /// Chooses 👍 in a menu, which adds it or takes it back. What a menu failed to do does not count
    /// against the next one.
    private func toggleThumb(in menu: String, open: () -> Bool) {
        let chip = reaction("👍, 1, including you")
        let wasThere = chip.exists
        guard open() else { return XCTFail("the \(menu) opens") }
        let choice = named("👍")
        guard choice.waitForExistence(timeout: 10) else {
            keep("no reactions in the \(menu)")
            XCTFail("the \(menu) has reactions")
            // Beside the menu, which closes it.
            return app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap()
        }
        keep("reactions in the \(menu)")
        choice.tap()
        let isChanged =
            wasThere
            ? chip.waitForNonExistence(timeout: patience)
            : chip.waitForExistence(timeout: patience)
        XCTAssert(isChanged, "a choice in the \(menu) changes the reaction")
        keep("reaction changed from the \(menu)")
        if chip.exists { expectAboveTheField(chip) }
    }

    /// The one under a message that VoiceOver calls this.
    private func reaction(_ name: String) -> XCUIElement { named("reaction", labelled: name) }

    /// Someone in the list of who reacted.
    private func person(_ name: String) -> XCUIElement { named("reactor", labelled: name) }

    private func named(_ identifier: String, labelled label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func closePanel() {
        named("panel-close").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
    }
}
