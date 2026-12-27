//! Someone who keeps their conversations in order: they mark a channel as read without opening it,
//! look up who reacted, find an earlier message again, close a conversation, write to a person whom
//! they find by name, and block people.

import XCTest

@MainActor final class EverydayTests: Journey {
    private let lia = LoopbackServer.introduced

    /// Needs a device on which the app has saved nothing yet.
    func testAMessageIsFoundAndSomebodyIsWrittenToAndBlocked() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let reacted = try await server.receiveMessage(reactedWith: "🎉")
        try await server.receiveDirectMessages()
        try await server.introducePeople()

        app.launch()
        try signIn(at: server)
        try await markAChannelAsRead(at: server)
        try lookUpWhoReacted(to: message(reacted))
        try await findAnEarlierMessage(at: server)

        app.tabBars.firstMatch.buttons["Direct"].tap()
        try see("direct conversations", row("direct-row", saying: lia))
        try blockFromTheList()
        try closeFromTheList()
        // Which brings their conversation back, with all that was in it.
        try writeToSomebodyFoundByName()
        try blockInTheConversation()

        named("back").tap()
        try see("direct conversations again", row("direct-row", saying: lia))
        try await server.refuseDirectConversation()
        row("direct-row", saying: lia).tap()
        try see("conversation that the server refuses", named("blocked"))
        XCTAssertFalse(named("unblock").exists, "only the other person can change that")
    }

    private func markAChannelAsRead(at server: LoopbackServer) async throws {
        try await server.receiveMessageElsewhere()
        // The channels above it are unread as well.
        let unread = row("channel-row", saying: LoopbackServer.emptyChannel, "Unread")
        try see("unread channel", unread)
        try choose("Mark as read", in: "menu from holding a channel", of: unread)
        XCTAssert(unread.waitForNonExistence(timeout: patience), "the channel is read")
        keep("channel marked as read")
    }

    private func lookUpWhoReacted(to message: XCUIElement) throws {
        named("channel-row").tap()
        try see("message with reactions", message)
        let choice = app.buttons["View reactions"]
        XCTAssert(
            hold(message, at: Self.beginningOfWords, for: choice), "the menu has the reactions")
        choice.tap()
        let person = row("reactor", saying: lia)
        try see("who reacted", person)
        person.tap()
        try see("profile inside the panel of reactions", named("message-person"))
        closePanel()
        named("back").tap()
        try see("channels again", named("channel-row"))
    }

    private func findAnEarlierMessage(at server: LoopbackServer) async throws {
        let beginning = try await server.leaveSomethingToFind()
        named("channel-row").tap()
        try see("conversation to search", named("open-search"))
        named("open-search").tap()
        try see("filters of a search", named("search-filter"))
        let field = named("search-field")
        write("bold from:member-0", in: field)
        let author = row("search-choice", saying: LoopbackServer.author)
        try see("people to search for", author)
        author.tap()

        let found = row("search-result", saying: beginning)
        try see("what was found, over the keyboard", found)
        app.typeText("\n")
        XCTAssert(
            app.keyboards.firstMatch.waitForNonExistence(timeout: patience),
            "the Search key makes room for the results")
        keep("what was found")
        let asked = try await server.lastSearch()
        XCTAssertEqual(asked?.text, "bold", "the words are those that were written")
        XCTAssertNotNil(asked?.author, "the filter is not one of the words")

        try await lookOnlyAtToday(found, at: server)
        found.tap()
        XCTAssert(field.waitForNonExistence(timeout: patience), "the search closes")
        try see("message that was found", message(beginning))
        XCTAssert(
            named("way-down").waitForExistence(timeout: patience),
            "it is further up than the newest")
        named("back").tap()
        try see("channels after the search", named("channel-row"))
    }

    /// Adds a second filter, whose day comes from the calendar.
    private func lookOnlyAtToday(_ found: XCUIElement, at server: LoopbackServer) async throws {
        let more = named("search-more")
        try see("filters that can be added", more)
        // The dates are the last of them.
        more.swipeLeft()
        named("search-more", labelled: "during:").tap()
        try see("way to the calendar", named("search-calendar"))
        named("search-calendar").tap()
        try see("calendar", named("choose-day"))
        keep("calendar of a search")
        named("choose-day").tap()
        XCTAssert(named("choose-day").waitForNonExistence(timeout: patience), "the panel closes")
        try see("what was found today", found)
        let asked = try await server.lastSearch()
        XCTAssertEqual(asked?.text, "bold", "the words stay")
        XCTAssertNotNil(asked?.author, "the first filter stays")
        XCTAssertNotNil(asked?.dateStart, "the day is asked for")
        XCTAssertEqual(asked?.dateStart, asked?.dateEnd, "it is a single day")
    }

    private func blockFromTheList() throws {
        let other = row("direct-row", saying: "member-00002")
        try choose("Block", in: "menu from holding a conversation", of: other)
        XCTAssert(
            other.waitForNonExistence(timeout: patience), "whoever is blocked leaves the list")
        keep("one conversation is left")
    }

    private func closeFromTheList() throws {
        let conversation = row("direct-row", saying: lia)
        try see("conversation to close", conversation)
        try choose(
            "Close conversation", in: "menu with a way to close a conversation", of: conversation)
        XCTAssert(
            conversation.waitForNonExistence(timeout: patience), "a closed one leaves the list")
        keep("conversation closed")
    }

    private func writeToSomebodyFoundByName() throws {
        named("new-message").tap()
        try see("new message", named("candidate"))
        XCTAssert(
            app.keyboards.firstMatch.waitForExistence(timeout: patience),
            "the keyboard is up at once")
        keep("new message with the keyboard")
        write("moreau", in: named("find-person"))
        XCTAssert(
            row("candidate", saying: "member-00003").waitForNonExistence(timeout: patience),
            "only who matches is left")
        let person = row("candidate", saying: lia)
        try see("found by name", person)
        person.tap()
        XCTAssert(named("find-person").waitForNonExistence(timeout: patience), "the panel closes")
        try see("conversation with them", named("message"))
    }

    private func blockInTheConversation() throws {
        // The field can be there before them.
        let author = row("author", saying: lia)
        try see("messages from them", author)
        // The name is at the beginning of the line.
        tap(author, right: 20, down: 10)
        try see("profile of whom they write to", named("profile"))
        // On a low screen a profile with a banner and a status has no room for all that it offers.
        if !named("block-person").isHittable { named("profile").swipeUp() }
        try see("profile with Block", named("block-person"))
        named("block-person").tap()
        try see("profile with Unblock", named("unblock-person"))
        closePanel()
        try see("blocked conversation", named("unblock"))
        XCTAssert(
            named("message").waitForNonExistence(timeout: patience), "nobody can write any more")
        named("unblock").tap()
        try see("conversation after the unblock", named("message"))
        try see("its messages are back", author)
    }
}
