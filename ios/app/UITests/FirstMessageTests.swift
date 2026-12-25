//! A person's first visit, on the SDK's own server: they add it, sign in, read, send a message, and
//! find it again after the app was closed.

import XCTest

@MainActor final class FirstMessageTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testTheFirstMessageIsThereAfterARestart() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let newest = message(server.newestMessage)
        let words = "The kettle is on"

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))

        named("channel-row").tap()
        try see("conversation", newest)
        app.swipeDown()
        app.swipeDown()
        try see("older messages", named("way-down"))
        named("way-down").tap()
        try see("newest messages again", newest)

        write(words, in: named("message"))
        try see("message written", named("send"))
        named("send").tap()
        try see("message sent", message(words))
        // The line under it goes once the server has the message.
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")
        keep("message arrived")
        expectAboveTheField(message(words))

        named("back").tap()
        let servers = app.tabBars.firstMatch.buttons["Servers"]
        try see("channels after writing", servers)
        servers.tap()
        try see("servers", named("server-row"))

        app.terminate()
        app.launch()
        try see("channels after a restart", named("channel-row"))
        named("channel-row").tap()
        try see("message after a restart", message(words))
    }
}
