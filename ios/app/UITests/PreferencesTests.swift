//! A person decides how Papo writes, reads and leads out, and sees that each of it counts: a link asks
//! first until its host is trusted, the return key sends, and a conversation opens where it was left.
//! Never touches the language, which leaves the app.

import PapoFFI
import XCTest

@MainActor final class PreferencesTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testPreferencesCount() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        try await server.receiveLink(to: .page)
        named("channel-row").tap()
        try askAboutALink()
        named("back").tap()

        try see("your picture in the pill", named("you"))
        named("you").tap()
        try trustADomain()
        try reconnectAndClear()
        try chooseHowToWriteAndRead()
        named("back").tap()

        try see("channels again", named("channel-row"))
        named("channel-row").tap()
        try sendWithTheReturnKey()
        try findTheGifsBesideTheEmoji()
        try comeBackToAPlace()
    }

    private func askAboutALink() throws {
        let card = named("link-preview")
        XCTAssert(card.waitForExistence(timeout: patience), "the link has a card")
        keep("card of a link")
        // Its button lies behind the words, where XCTest may not call it touchable.
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        // To look at: the sheet is as high as what it holds, and the host stands out.
        try see("question about a link", named("confirmation-action"))
        let trusts = app.switches["Always open links from register.example"]
        XCTAssert(trusts.exists, "its host can be trusted")
        named("confirmation-cancel").tap()
        XCTAssert(
            named("confirmation-cancel").waitForNonExistence(timeout: patience),
            "the question closes")
        try openThePage(of: card)
    }

    /// The Mac may not reach the page, which leaves Apple's own words about that in its place.
    private func openThePage(of card: XCUIElement) throws {
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        try see("question again", named("confirmation-action"))
        named("confirmation-action").tap()
        let away = app.buttons.matching(NSPredicate(format: "label IN {'Done', 'Close'}"))
            .firstMatch
        try see("page over Papo", away)
        XCTAssertEqual(app.state, .runningForeground, "Papo is still there")
        close(away)
        XCTAssert(away.waitForNonExistence(timeout: patience), "the page closes")
        try see("conversation again", card)
    }

    /// Another process draws the page, and its button did nothing for the first walk that touched it. So
    /// this tries every way out there is, and the picture says which one it was.
    private func close(_ away: XCUIElement) {
        let itsProcess = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
        let ways: [(name: String, touch: () -> Void)] = [
            ("the button", { away.tap() }),
            (
                "its place",
                {
                    self.app.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: away.frame.midX, dy: away.frame.midY)).tap()
                }
            ),
            (
                "its process",
                {
                    let button = itsProcess.buttons[away.label].firstMatch
                    if button.exists { button.tap() }
                }
            ),
            (
                "a swipe",
                {
                    let edge = self.app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                    edge.press(
                        forDuration: 0.05, thenDragTo: edge.withOffset(CGVector(dx: 360, dy: 0)))
                }
            ),
        ]
        for way in ways where away.exists {
            way.touch()
            if away.waitForNonExistence(timeout: 10) { return keep("page closed with \(way.name)") }
        }
    }

    private func trustADomain() throws {
        try openPlace("General", at: "you")
        let confirms = app.switches["Confirm external links, Ask before opening a site"]
        try see("general", confirms)
        XCTAssertEqual(confirms.value as? String, "1", "links ask at first")
        named("trusted-domains").tap()
        try see("no trusted domains", named("add-domain"))
        named("add-domain").tap()
        write("harbour\n", in: named("domain"))
        try see("a word is no domain", named("feedback"))
        write(".example\n", in: named("domain"))
        try see("trusted domain", named("remove-domain"))
        XCTAssertEqual(named("remove-domain").label, "Remove harbour.example")
        named("remove-domain").tap()
        XCTAssert(
            named("remove-domain").waitForNonExistence(timeout: patience), "it is off the list")
        named("back").tap()
        try see("general again", confirms)
        named("back").tap()
    }

    private func reconnectAndClear() throws {
        try openPlace("Diagnostics", at: "you again")
        try see("diagnostics", row("connection", saying: "Connected"))
        named("reconnect-now").tap()
        keep("reconnecting")
        XCTAssert(
            row("connection", saying: "Connected").waitForExistence(timeout: patience),
            "it is connected again")
        named("clear-media-cache").tap()
        try see("question about the cache", named("confirmation-action"))
        named("confirmation-action").tap()
        XCTAssert(
            named("confirmation-action").waitForNonExistence(timeout: patience),
            "the question closes")
        XCTAssertFalse(named("feedback").waitForExistence(timeout: 3), "it could be cleared")
        keep("cleared cache")
        named("back").tap()
    }

    private func chooseHowToWriteAndRead() throws {
        try openPlace("Conversations", at: "you once more")
        let sends = app.switches["Enter to send, The keyboard’s return key sends"]
        try see("conversations", sends)
        turn(sends, to: "1")
        turn(
            app.switches["Separate GIF button, Beside the emoji button, not inside its panel"],
            to: "0")
        turn(app.switches["Open at the newest message, Off, you return where you left"], to: "0")
        app.swipeUp()
        keep("media")
        showLinksInOneLine()
        named("back").tap()
        XCTAssert(row("settings-place", saying: "General").waitForExistence(timeout: patience))
    }

    /// The journey goes on without it.
    private func showLinksInOneLine() {
        let links = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Links that have a card")
        ).firstMatch
        guard links.waitForExistence(timeout: 10) else {
            return XCTFail("the choice is a button in its row")
        }
        links.tap()
        let oneLine = app.buttons["One line"]
        guard oneLine.waitForExistence(timeout: 10) else {
            return XCTFail("its menu has the choices")
        }
        keep("choices for links")
        oneLine.tap()
        keep("links in one line")
    }

    private func sendWithTheReturnKey() throws {
        XCTAssert(named("link-preview").waitForExistence(timeout: patience), "the card shows")
        keep("a link in one line over its card")
        write("Sent by the return key", in: named("message"))
        keep("return key that sends")
        app.typeText("\n")
        try see("sent message", message("Sent by the return key"))
    }

    private func findTheGifsBesideTheEmoji() throws {
        XCTAssertFalse(named("gifs").exists, "one button for both")
        named("emoji").tap()
        let part = app.buttons["GIFs"]
        try see("panel with two parts", part)
        part.tap()
        try see("GIFs in the panel of the emoji", named("gif-list"))
        named("emoji").tap()
        XCTAssert(part.waitForNonExistence(timeout: patience), "the panel closes")
    }

    private func comeBackToAPlace() throws {
        // Without the keyboard, which would not be there either after coming back.
        named("back").tap()
        try see("channels without the keyboard", named("channel-row"))
        named("channel-row").tap()
        try see("the newest message once more", message("Sent by the return key"))
        for _ in 1...3 { app.swipeDown() }
        try see("further up", named("way-down"))
        // It may still roll.
        Thread.sleep(forTimeInterval: 2)
        // The first one can lie under the title.
        let shown = app.descendants(matching: .any).matching(identifier: "message-text")
            .allElementsBoundByIndex.first { $0.frame.minY > 150 }
        let words = try XCTUnwrap(shown?.label, "a message shows")
        // Asked by its words: which one is the first can change from one question to the next.
        let height = message(words).frame.minY
        named("back").tap()
        try see("channels at last", named("channel-row"))
        named("channel-row").tap()
        // Not `see`: XCTest finds no point to touch on some long messages.
        XCTAssert(message(words).waitForExistence(timeout: patience), "the message is there")
        keep("the place that was left")
        XCTAssert(named("way-down").waitForExistence(timeout: patience), "it is not at the end")
        let moved = message(words).frame.minY - height
        XCTAssertLessThan(abs(moved), 2, "the message is just as far down")
    }
}
