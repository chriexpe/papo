//! A person answers a message with more than letters. They react to it with an emoji from the panel of
//! all of them, write with that panel, name somebody and an emoji through the suggestions, and swipe the
//! message to answer it. Then they swipe the other way, back to the channels.

import XCTest

@MainActor final class EmojiAndMentionTests: Journey {
    /// The beginning of a message's words. On a wide iPhone their middle is a link.
    private static let beginning = CGVector(dx: 0.1, dy: 0.15)

    /// Needs a device on which the app has saved nothing yet.
    func testAMessageIsAnsweredWithEmojiAndAMention() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.addEmoji(try XCTUnwrap(Data(base64Encoded: Self.ball)), named: "jump")
        // The newest message begins with this person's name from then on.
        try await server.introducePeople()

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message("@" + LoopbackServer.introduced))
        let newest = message(try await server.receiveMessage(reactedWith: "🎉"))
        let lowest = reaction("🎉, 2")
        try see("newest message", lowest)

        try react(to: newest)
        write("Soup ", in: named("message"))
        let place = lowest.frame.maxY
        try pickFromThePanel()
        expect(lowest, at: place, "the panel takes the keyboard's place")
        write("@li", in: named("message"), at: CGVector(dx: 0.01, dy: 0.5))
        XCTAssert(
            named("emoji-search").waitForNonExistence(timeout: patience), "the panel goes")
        expect(lowest, at: place, "the keyboard takes the panel's place")
        try takeSuggestions()

        try answerWithASwipe(newest)
        swipe(newest, from: 0.3, to: 0.95)
        try see("channels after the swipe back", named("channel-row"))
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

    private func pickFromThePanel() throws {
        keep("keyboard before the panel")
        named("emoji").tap()
        XCTAssert(
            app.keyboards.firstMatch.waitForNonExistence(timeout: patience), "the keyboard goes")
        try see("every emoji over the field", emoji("jump"))
        section("Food and drink").tap()
        try see("food", emoji("🍇"))
        emoji("🍇").tap()
        emoji("🍇").tap()
        expectWritten("Soup 🍇🍇")
        keep("two picked")
    }

    /// The first is for what was typed in front of the rest, and the second is typed where that one
    /// left the caret.
    private func takeSuggestions() throws {
        let person = suggestion(LoopbackServer.introduced + ", @member-00001")
        try see("people offered", person)
        person.tap()
        expectWritten("@Lia Moreau Soup 🍇🍇")
        keep("person mentioned")
        app.typeText(":jum")
        let jump = suggestion(":jump:, Server emoji")
        try see("emoji offered", jump)
        jump.tap()
        expectWritten("@Lia Moreau :jump: Soup 🍇🍇")
        XCTAssert(app.keyboards.firstMatch.exists, "the keyboard stays")
        keep("emoji written by its name")
    }

    private func answerWithASwipe(_ message: XCUIElement) throws {
        swipe(message, from: 0.8, to: 0.4)
        try see("answering", named("reply-bar"))
        try lookAgain(at: message)
        named("send").tap()
        try see("answer sent", named("open-original"))
        XCTAssert(named("reply-bar").waitForNonExistence(timeout: patience), "the reply ends")
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the answer arrives")
        keep("answer arrived")
    }

    /// Reads what is answered once more, from an emoji search that lies over it.
    private func lookAgain(at message: XCUIElement) throws {
        named("emoji").tap()
        let search = named("emoji-search")
        try see("every emoji while answering", search)
        search.tap()
        expect("a search pulls the panel over the message") {
            search.frame.minY < message.frame.maxY
        }
        keep("emoji search over the message")
        named("reply-bar").tap()
        expect("the panel makes room for the message") {
            search.frame.minY > message.frame.maxY
        }
        try see("message that is answered", message)
        named("emoji").tap()
        XCTAssert(search.waitForNonExistence(timeout: patience), "the panel closes")
    }

    /// Moves a finger along the first line of `message`, between two parts of the screen's width.
    private func swipe(_ message: XCUIElement, from start: CGFloat, to end: CGFloat) {
        let line = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 0, dy: message.frame.minY + 10))
        let width = app.frame.width
        line.withOffset(CGVector(dx: width * start, dy: 0)).press(
            forDuration: 0.05, thenDragTo: line.withOffset(CGVector(dx: width * end, dy: 0)))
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

    private func suggestion(_ name: String) -> XCUIElement { named("suggestion", labelled: name) }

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
