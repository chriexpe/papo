//! A person answers a message with more than letters. They react to it with an emoji from the panel of
//! all of them, write with that panel, name somebody and an emoji through the suggestions, and swipe the
//! message to answer it. Then they swipe the other way, back to the channels.

import XCTest

@MainActor final class EmojiAndMentionTests: Journey {
    /// How far down the row of the message field reaches without a keyboard or a panel. The field itself
    /// ends higher once its text has the buttons below it.
    private var restingEnd: CGFloat = 0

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
        restingEnd = named("attach").frame.maxY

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
        // At speed: iOS takes a page back that somebody only pulled halfway and let go of.
        swipe(newest, from: 0.1, to: 0.95, velocity: .fast)
        // A busy Mac can let go halfway all the same.
        if !named("channel-row").waitForExistence(timeout: 10) {
            swipe(newest, from: 0.1, to: 0.95, velocity: .fast)
        }
        try see("channels after the swipe back", named("channel-row"))
    }

    private func react(to message: XCUIElement) throws {
        let more = named("More emoji")
        XCTAssert(
            hold(message, at: Self.beginningOfWords, for: more), "the menu leads to every emoji")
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
        // The one that was just reacted with comes first, which leaves no room for others on a small
        // screen.
        try see("every emoji over the field", emoji("🦀"))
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
        keep("emoji in the field")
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
        // As low as without the panel, whatever stands over it.
        XCTAssertEqual(
            named("attach").frame.maxY, restingEnd, accuracy: 1, "the field stays in place")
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
        XCTAssert(
            app.keyboards.firstMatch.waitForExistence(timeout: patience),
            "the button brought the keyboard back")
    }

    /// Moves a finger along the first line of `message`, between two parts of the screen's width.
    private func swipe(
        _ message: XCUIElement, from start: CGFloat, to end: CGFloat,
        velocity: XCUIGestureVelocity = .default
    ) {
        let line = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 0, dy: message.frame.minY + 10))
        let width = app.frame.width
        line.withOffset(CGVector(dx: width * start, dy: 0)).press(
            forDuration: 0.05, thenDragTo: line.withOffset(CGVector(dx: width * end, dy: 0)),
            withVelocity: velocity, thenHoldForDuration: 0)
    }

    private var written: String { named("message").value as? String ?? "" }

    private func expectWritten(_ text: String) {
        expect("the field says \(text)") { written == text }
    }

    private func expect(_ element: XCUIElement, at place: CGFloat, _ what: String) {
        expect(what + ", and the messages stay") { abs(element.frame.maxY - place) <= 2 }
    }

    /// The first one that VoiceOver calls this. One can be in two sections.
    private func emoji(_ name: String) -> XCUIElement { named("emoji-cell", labelled: name) }

    private func section(_ name: String) -> XCUIElement { named("emoji-section", labelled: name) }

    private func suggestion(_ name: String) -> XCUIElement { named("suggestion", labelled: name) }

    /// A GIF of a ball that jumps, in four images.
    static let ball = """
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
