//! A person looks for an emoji in the panel with all of them: first to react with one, from a message's
//! menu, then to write one. They pick several, among them the server's own, which moves.

import XCTest

@MainActor final class EmojiPanelsTests: Journey {
    /// The beginning of a message's words. On a wide iPhone their middle is a link.
    private static let beginning = CGVector(dx: 0.1, dy: 0.15)

    /// Needs a device on which the app has saved nothing yet.
    func testAnyEmojiIsFoundForAReactionAndWhileWriting() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.addEmoji(try XCTUnwrap(Data(base64Encoded: Self.ball)), named: "jump")

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))
        let newest = message(try await server.receiveMessage(reactedWith: "🎉"))
        let lowest = reaction("🎉, 2")
        try see("newest message", lowest)

        try react(to: newest)
        write("Soup ", in: named("message"))
        let place = lowest.frame.maxY
        try pickWhileWriting()
        expect(lowest, at: place, "the panel takes the keyboard's place")
        try pullUpAndGoBackToWriting()
        expect(lowest, at: place, "the keyboard takes the panel's place")

        try pickAtTheBeginning(closingAt: newest)
        try search()
    }

    private func react(to message: XCUIElement) throws {
        let more = named("More emoji")
        XCTAssert(hold(message, at: Self.beginning, for: more), "the menu leads to every emoji")
        try see("menu of a hold", more)
        more.tap()
        try see("every emoji for a reaction", emoji("jump"))
        write("crab", in: named("emoji-search"))
        try see("crab found", emoji("🦀"))
        emoji("🦀").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "a pick closes the panel")
        try see("reacted with the crab", reaction("🦀, 1, including you"))
    }

    private func pickWhileWriting() throws {
        keep("keyboard before the panel")
        named("emoji").tap()
        XCTAssert(
            app.keyboards.firstMatch.waitForNonExistence(timeout: patience), "the keyboard goes")
        try see("every emoji over the field", emoji("jump"))
        emoji("jump").tap()
        section("Food and drink").tap()
        try see("food", emoji("🍇"))
        emoji("🍇").tap()
        emoji("🍇").tap()
        expectWritten("Soup :jump:🍇🍇")
        keep("three picked")
    }

    private func pullUpAndGoBackToWriting() throws {
        let search = named("emoji-search")
        let low = search.frame.minY
        let middle = emoji("🍇").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(
            forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -120)))
        expect("the panel grows over the messages") { search.frame.minY < low - 50 }
        keep("panel over the messages")
        // The keyboard comes back with a tap, which can miss on a busy Mac.
        write("!", in: named("message"))
        XCTAssert(search.waitForNonExistence(timeout: patience), "the panel goes")
        keep("keyboard after the panel")
    }

    /// The field tells where its caret is only while it has the keyboard, and the panel takes that.
    private func pickAtTheBeginning(closingAt message: XCUIElement) throws {
        named("message").coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
        named("emoji").tap()
        // In use since the reaction, so it is among the first.
        try see("panel for the beginning of the text", emoji("🦀"))
        emoji("🦀").tap()
        emoji("🦀").tap()
        expect("both go in where the caret was") { written.hasPrefix("🦀🦀Soup") }
        keep("two picked at the beginning")
        message.coordinate(withNormalizedOffset: Self.beginning).tap()
        XCTAssert(
            named("emoji-search").waitForNonExistence(timeout: patience),
            "a tap on the messages closes the panel")
        keep("panel closed")
    }

    private func search() throws {
        named("emoji").tap()
        try see("panel without a keyboard before it", named("emoji-search"))
        write("jum", in: named("emoji-search"))
        try see("search over the messages", emoji("jump"))
        named("emoji").tap()
        XCTAssert(
            named("emoji-search").waitForNonExistence(timeout: patience),
            "its button closes the panel")
        XCTAssert(
            app.keyboards.firstMatch.waitForNonExistence(timeout: patience),
            "the search's keyboard goes too")
        keep("panel closed by its button")
    }

    private var written: String { named("message").value as? String ?? "" }

    private func expectWritten(_ text: String) {
        expect("the field says \(text)") { written == text }
    }

    private func expect(_ element: XCUIElement, at place: CGFloat, _ what: String) {
        expect(what + ", and the messages stay") { abs(element.frame.maxY - place) <= 2 }
    }

    /// Waits for what takes a moment, as a motion does.
    private func expect(_ what: String, _ isSo: () -> Bool) {
        let end = Date.now.addingTimeInterval(20)
        while !isSo(), Date.now < end { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssert(isSo(), what)
    }

    /// The first one that VoiceOver calls this. One can be in two sections.
    private func emoji(_ name: String) -> XCUIElement { named("emoji-cell", labelled: name) }

    private func section(_ name: String) -> XCUIElement { named("emoji-section", labelled: name) }

    private func reaction(_ name: String) -> XCUIElement { named("reaction", labelled: name) }

    private func named(_ identifier: String, labelled label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// A GIF of a ball that jumps, in four images.
    private static let ball = """
        R0lGODlhKAAoAIEAAAAAAP+MPDyW/wAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQJDwAAACwAAAAAKAAo\
        AAAIgAABCBxIsKDBgwgTKlzIsKHDhxAjSjQYoKLFiQ0taryIEeHGjwE6UgT5USRBkiVNAkAJUiXLlCJf\
        bnQpk2PMmhVVrqypc6fMnj5RAhXIcujJmUaTKl3KtKnTp1CjSp1KtarVq1iVCtjKtavXr2C7IgxLtqzX\
        sWbThkWrti3XqwEBACH5BAkPAAAALAQADAAgABsAgQAAAP+MPDyW/wAAAAhnAAEIHEhwYICDCAsqXKgQ\
        ocOEDCMafEhRYkSKGANYXJix4kaCHTF+nBjS4UiBJR+eBJDS5MmWEF+2XIlyJk2WJW+SFKkTpMqeQIMK\
        HUq0qNGjSIUKWMq0qdOnUKNKnUq1qtWrWKMGBAAh+QQJDwAAACwEABQAIAATAIEAAAD/jDw8lv8AAAAI\
        XAABCBxIcGCAgwgLKlyoEKHDhAwjGnxIUWJEihgDWFyYseJGgh0xfpwY0uFIgSUfngSQ0uTJlhBftlyJ\
        ciZNliVvkhSpE6TKjQKCCh1KtKjRo0iTKl3KtKnTowEBACH5BAkPAAAALAQADAAgABsAgQAAAP+MPDyW\
        /wAAAAhnAAEIHEhwYICDCAsqXKgQocOEDCMafEhRYkSKGANYXJix4kaCHTF+nBjS4UiBJR+eBJDS5MmW\
        EF+2XIlyJk2WJW+SFKkTpMqeQIMKHUq0qNGjSIUKWMq0qdOnUKNKnUq1qtWrWKMGBAA7
        """
}
