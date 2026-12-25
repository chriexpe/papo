//! A person whom two others wrote to: they find both conversations in Direct, read one, answer in it
//! and go back to the list.

import XCTest

@MainActor final class DirectConversationTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testADirectConversationIsReadAndAnswered() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.receiveDirectMessages()
        let words = "The kettle is on"

        app.launch()
        try signIn(at: server)
        let direct = app.tabBars.firstMatch.buttons["Direct"]
        try see("channels, unread direct messages", direct)

        direct.tap()
        try see("direct, unread", named("direct-row"))
        named("direct-row").tap()
        // So few that the first of them is on the screen too.
        try see("direct conversation", message("Message "))

        write(words, in: named("message"))
        try see("direct message written", named("send"))
        named("send").tap()
        try see("direct message sent", message(words))
        // The line under it goes once the server has the message.
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")
        keep("direct message arrived")
        expectAboveTheField(message(words))

        named("back").tap()
        try see("direct, one read", named("direct-row"))
    }
}
