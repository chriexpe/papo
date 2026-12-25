//! Someone who was away for a while. Many messages wait in a conversation that they had read, so they go
//! to the oldest one that they skipped, then down in two steps past what came meanwhile, and clear the
//! rest.

import XCTest

@MainActor final class CatchUpTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testSkippedMessagesAreFoundAndCleared() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let unread = row("channel-row", saying: "boundary-channel-0000", "Unread")

        app.launch()
        try signIn(at: server)
        try see("unread channel", unread)
        try readToTheEnd(of: unread, untilNewest: server.newestMessage)

        // Several screens of them, and few enough to be loaded when the conversation opens.
        let waiting = try await server.receiveSeveral(40)
        try see("channel where many messages wait", unread)
        unread.tap()
        try see("newest of many", message(waiting.newest))
        try goToTheOldestSkipped(waiting.oldest)
        let late = try await server.receiveSeveral(25)
        try goDownInTwoSteps(past: late.oldest, to: late.newest)
        try clear(at: late.newest)
    }

    /// Only what comes after a place that was read can be skipped.
    private func readToTheEnd(of channel: XCUIElement, untilNewest newest: String) throws {
        channel.tap()
        try see("conversation", message(newest))
        XCTAssertFalse(hourglass.exists, "nothing is skipped by opening it for the first time")
        named("back").tap()
        try see("channels again", named("channel-row"))
        XCTAssert(channel.waitForNonExistence(timeout: patience), "the channel is read")
    }

    /// What to look at in the pictures: light at the upper edge of the messages first, and at the lower
    /// one from the oldest message on. The ring around the hourglass is full first, and shorter then.
    private func goToTheOldestSkipped(_ oldest: String) throws {
        try see("skipped messages", hourglass)
        XCTAssert(wayDown("Clear catch-up block").exists, "the reader is at the newest message")
        expect("the hourglass says how many are left") { left != nil }
        let all = left ?? 0

        hourglass.tap()
        try arrive("oldest skipped message", at: message(oldest))
        expectTheLine(above: message(oldest))
        expect("what shows there is not skipped any more") { (left ?? all) < all }
        keep("fewer are left")
    }

    private func goDownInTwoSteps(past firstNew: String, to newest: String) throws {
        let toFirstNew = wayDown("Go to first new message")
        try see("way down to what came meanwhile", toFirstNew)
        toFirstNew.tap()
        try arrive("first new message", at: message(firstNew))
        let toNewest = wayDown("Latest messages")
        try see("way down to the newest", toNewest)
        toNewest.tap()
        try see("newest message", message(newest))
    }

    private func clear(at newest: String) throws {
        let clearing = wayDown("Clear catch-up block")
        try see("what was skipped can be cleared", clearing)
        XCTAssert(hourglass.exists, "something is still skipped")
        clearing.tap()
        XCTAssert(hourglass.waitForNonExistence(timeout: patience), "nothing is skipped any more")
        XCTAssert(
            named("way-down").waitForNonExistence(timeout: patience), "there is nowhere to go")
        XCTAssert(message(newest).isHittable, "the newest message still shows")
        keep("caught up")
    }

    /// The journey goes on without it.
    private func expectTheLine(above message: XCUIElement) {
        let line = named("new-messages")
        guard line.waitForExistence(timeout: 10) else {
            return XCTFail("a line stands above the first message that is new")
        }
        XCTAssertLessThan(line.frame.midY, message.frame.minY, "the line is above the message")
    }

    /// The list glides, which XCTest does not wait for. It ends with this message under the title.
    private func arrive(_ stop: String, at message: XCUIElement) throws {
        XCTAssert(message.waitForExistence(timeout: patience), "the list goes to: \(stop)")
        var before = CGRect.null
        expect("the list comes to rest") {
            defer { before = message.frame }
            return message.frame == before
        }
        try see(stop, message)
        XCTAssertLessThan(message.frame.minY, app.frame.midY, "it is at the top of the screen")
    }

    private var hourglass: XCUIElement { named("oldest-skipped") }

    /// How many skipped messages are left, as VoiceOver says it.
    private var left: Int? { (hourglass.value as? String).flatMap { Int($0) } }

    private func wayDown(_ step: String) -> XCUIElement { named("way-down", labelled: step) }
}
