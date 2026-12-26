//! Someone who looks after their account: they block a person and take that back, see where they are
//! signed in, change their password, sign out, and try a link that sets a new one.
//!
//! No stop is kept while a link that works is on the screen.

import XCTest

@MainActor final class AccountSafetyTests: Journey {
    private let newPassword = "Bread-Before-Sunrise-4!"
    /// Whom they block.
    private let person = LoopbackServer.author

    /// Needs a device on which the app has saved nothing yet.
    func testAnAccountIsLookedAfter() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.makeOwner()
        app.launch()
        try signIn(at: server)

        // The name stands over the first message of several, and this one begins anew.
        _ = try await server.receiveMessages(1)
        try blockSomebodyAndMakeThemALink()
        try see("your picture in the pill", named("you"))
        named("you").tap()
        try see("you, with the account", place("Privacy and security"))
        place("Privacy and security").tap()
        try anonymizeAttachments()
        try unblock()
        try lookAtTheSessions()
        try changeThePassword()
        try signOut()
        try tryALinkThatDoesNotWork(on: server)
    }

    private func blockSomebodyAndMakeThemALink() throws {
        named("channel-row").tap()
        let author = row("author", saying: person)
        try see("channel", author)
        tap(author, right: 20, down: 10)
        try see("profile, for the owner of the server", named("offer-recovery"))
        named("block-person").tap()
        try see("profile, blocked", named("unblock-person"))

        named("offer-recovery").tap()
        try see("before the link is made", named("generate-link"))
        named("generate-link").tap()
        XCTAssert(named("copy-link").waitForExistence(timeout: patience), "there is a link")
        XCTAssert(named("made-link").exists, "it shows")
        named("copy-link").tap()
        closePanel()
        named("back").tap()
    }

    private func anonymizeAttachments() throws {
        let anonymize = app.switches[
            "Anonymize new attachments, "
                + "Pictures, audio and video: only the media, under a random name"]
        try see("privacy and security", anonymize)
        XCTAssertEqual(anonymize.value as? String, "0", "it is off at first")
        // The middle of the row is its name, which turns nothing.
        anonymize.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        expect("it is on") { anonymize.value as? String == "1" }
    }

    private func unblock() throws {
        place("Blocked people").tap()
        try see("blocked people", row("blocked-person", saying: person))
        named("unblock").tap()
        try see("nobody is blocked", named("nobody-blocked"))
        named("back").tap()
    }

    private func lookAtTheSessions() throws {
        try see("nobody blocked any more", place("Active sessions"))
        place("Active sessions").tap()
        try see("active sessions", named("session"))
        named("end-session").tap()
        try see("before a session ends", named("confirmation-cancel"))
        named("confirmation-cancel").tap()
        XCTAssert(
            named("confirmation-cancel").waitForNonExistence(timeout: patience),
            "the question goes away")
        named("back").tap()
    }

    private func changeThePassword() throws {
        try see("before the password changes", named("change-password"))
        named("change-password").tap()
        try see("change password", named("new-password"))
        write(newPassword, in: named("new-password"))
        // Return leads to the next field, and from the last one saves.
        app.typeText("\n")
        app.typeText(newPassword)
        keep("new password written")
        app.typeText("\n")
        XCTAssert(
            named("repeat-password").waitForNonExistence(timeout: patience), "the panel closes")
        keep("password changed")
        refuseToSaveThePassword(within: 10)
        // The news that it worked lies over the title for a moment.
        XCTAssert(named("outcome").waitForNonExistence(timeout: patience), "the news goes away")
    }

    /// The new password let the account in again, so there is something to sign out of.
    private func signOut() throws {
        try see("still signed in", named("sign-out"))
        named("sign-out").tap()
        try see("before signing out", named("confirmation-action"))
        named("confirmation-action").tap()
        try see("signed out", named("server-row"))
        named("server-row").tap()
        try see("sign-in, with the way to a new password", named("use-recovery-link"))
    }

    /// The link is made up, so the server refuses it. It says nothing of its server, which the person
    /// has to choose. The panel that is open closes, or the page would lie under it.
    private func tryALinkThatDoesNotWork(on server: LoopbackServer) throws {
        app.tabBars.firstMatch.buttons["Servers"].tap()
        try see("servers before the link", named("add-server"))
        named("add-server").tap()
        try see("panel before the link", named("server-address"))
        app.open(try XCTUnwrap(URL(string: "papo-reset://passwordchange/nobody-made-this")))
        let choice = named("recovery-server")
        try see("link that was opened", choice)
        choice.tap()
        // Nobody is signed in there, so the app knows no more of it than its address.
        let address = server.address.replacingOccurrences(of: "http://", with: "")
        let item = app.buttons[address].firstMatch
        try see("servers to choose from", item)
        item.tap()
        write(newPassword, in: named("new-password"))
        app.typeText("\n")
        try see("link that does not work", named("feedback"))
    }

    private func place(_ name: String) -> XCUIElement { row("settings-place", saying: name) }
}
