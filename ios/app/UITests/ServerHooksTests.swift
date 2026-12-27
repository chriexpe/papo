//! Someone who lets other apps post on their server and looks up who did what: they make a webhook,
//! see its token once, change and revoke it, and narrow the audit log.
//!
//! No stop is kept while a token is on the screen.

import XCTest

@MainActor final class ServerHooksTests: Journey {
    private let old = "Weather"
    private let new = "Night builds"

    /// Needs a device on which the app has saved nothing yet.
    func testTheOwnerManagesWebhooksAndReadsTheAuditLog() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.makeOwner()
        try await server.leaveWebhook(named: old)
        try await server.leaveAnAuditLog()
        app.launch()
        try signIn(at: server)

        try openManagingPage("Webhooks")
        try see("the webhooks of the server", webhook(old))
        try makeOne()
        lookAtTheToken()
        try nameIt("Bakery")
        try findItWithoutItsToken("Bakery")
        try revoke("Bakery")
        try await revokeWhatTheServerKeepsAtFirst(server)

        named("back").tap()
        try see("the settings again", row("managing-page", saying: "Audit log"))
        row("managing-page", saying: "Audit log").tap()
        try see("what people did", entry("deleted a message"))
        try narrowTheLog()
        await part("a name in a sentence") { try touchAName() }
        try findSomebodyFurtherBack()
    }

    // MARK: - Webhooks

    private func webhook(_ name: String) -> XCUIElement { row("webhook", saying: name) }

    private func makeOne() throws {
        named("create-webhook").tap()
        try see("a new webhook", named("webhook-name"))
        write(new, in: named("webhook-name"))
        named("webhook-channel").tap()
        let channel = app.buttons["#boundary-channel-0001"].firstMatch
        try see("where it can post", channel)
        channel.tap()
        XCTAssert(channel.waitForNonExistence(timeout: patience), "the menu closes")
        keep("a webhook with a name and a channel")
        named("save-webhook").tap()
        try see("the page of the new webhook", named("reveal-token"))
        XCTAssert(
            row("webhook-channel-row", saying: "boundary-channel-0001").exists,
            "it posts in the channel that was chosen")
    }

    /// Its text is never compared or kept: a failure would write it down.
    private func lookAtTheToken() {
        let (token, hidden) = (named("webhook-token"), named("webhook-token-hidden"))
        XCTAssert(hidden.exists && !token.exists, "the token is hidden")
        named("copy-token").tap()
        XCTAssert(hidden.exists && !token.exists, "copying does not show it")
        named("reveal-token").tap()
        let isShown = token.waitForExistence(timeout: patience)
        named("reveal-token").tap()
        XCTAssert(token.waitForNonExistence(timeout: patience), "it is hidden again")
        XCTAssert(isShown, "it was there to read")
        keep("the token hidden again")
    }

    private func nameIt(_ name: String) throws {
        named("webhook-name-row").tap()
        try see("another name for the webhook", named("webhook-shown-name"))
        write(name, in: named("webhook-shown-name"))
        named("save-webhook-name").tap()
        XCTAssert(
            row("webhook-name-row", saying: name).waitForExistence(timeout: patience),
            "the webhook has the name")
    }

    private func findItWithoutItsToken(_ name: String) throws {
        named("back").tap()
        try see("the webhooks with the new one", webhook(name))
        webhook(name).tap()
        try see("a webhook that is not new any more", named("webhook-name-row"))
        XCTAssertFalse(named("reveal-token").exists, "its token cannot be shown again")
    }

    /// It is the last row, which a small screen has under its end.
    private func touchRevoke() {
        let row = named("revoke-webhook")
        for _ in 1...3 where !row.exists || row.frame.maxY > app.frame.height - 60 {
            app.swipeUp(velocity: .slow)
        }
        row.tap()
    }

    private func revoke(_ name: String) throws {
        touchRevoke()
        try confirm("before a webhook is revoked")
        try see("the webhooks without it", webhook(old))
        XCTAssertFalse(webhook(name).exists, "it is gone")
    }

    private func revokeWhatTheServerKeepsAtFirst(_ server: LoopbackServer) async throws {
        try await server.refuseNextRevocation()
        webhook(old).tap()
        try see("the older webhook", named("webhook-name-row"))
        touchRevoke()
        try confirm("before the older webhook is revoked")
        try see("a webhook that the server kept", named("try-again"))
        named("try-again").tap()
        try see("no webhooks", named("no-webhooks"))
    }

    // MARK: - Audit log

    private func entry(_ words: String...) -> XCUIElement {
        let entries = app.descendants(matching: .any).matching(identifier: "audit-entry")
        return words.reduce(entries) { entries, words in
            entries.matching(NSPredicate(format: "label CONTAINS %@", words))
        }.firstMatch
    }

    private func narrowTheLog() throws {
        let (deletion, emoji) = (entry("deleted a message"), entry("added the emoji", ":oven:"))
        XCTAssert(emoji.exists, "all kinds of things are in it")
        XCTAssertFalse(named("audit-clear").exists, "nothing narrows it")

        named("audit-deleted").tap()
        expect("only the deleted message is left") { deletion.exists && !emoji.exists }
        XCTAssert(named("audit-deleted").isSelected, "the chip says so")
        keep("deleted messages")
        named("audit-deleted").tap()
        XCTAssert(emoji.waitForExistence(timeout: patience), "the others are back")

        named("audit-type").tap()
        try see("the kinds of activity", app.buttons["Server"].firstMatch)
        app.buttons["Server"].firstMatch.tap()
        expect("only what was done to the server is left") { emoji.exists && !deletion.exists }
        XCTAssertEqual(named("audit-type").value as? String, "Server", "the chip says which")
        keep("activity of one kind")
        try clear()
        XCTAssert(deletion.waitForExistence(timeout: patience), "everything is back")
    }

    /// It is the last of the chips.
    private func clear() throws {
        let left = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 40, dy: named("audit-type").frame.midY))
        for _ in 1...3 where named("audit-clear").frame.maxX > app.frame.width {
            left.withOffset(CGVector(dx: app.frame.width - 80, dy: 0))
                .press(forDuration: 0.05, thenDragTo: left)
        }
        try see("the way back to everything", named("audit-clear"))
        named("audit-clear").tap()
        XCTAssert(
            named("audit-clear").waitForNonExistence(timeout: patience), "nothing narrows it")
    }

    /// The person who deleted a message stands at the beginning of the sentence.
    private func touchAName() throws {
        tap(entry("deleted a message"), right: 70, down: 14)
        expect("the log is about that person") {
            named("audit-person").value as? String == "@member-00002"
        }
        keep("what one person did")
        try clear()
    }

    /// Nothing of theirs is on the first page.
    private func findSomebodyFurtherBack() throws {
        let early = LoopbackServer.earlyMember
        write(early, in: named("audit-person"))
        app.typeText("\n")
        try see("nothing of that person yet", named("audit-more"))
        XCTAssert(named("no-activity").exists, "it says so")
        XCTAssertFalse(entry(early).exists)
        named("audit-more").tap()
        try see("what they did long ago", entry(early, "created"))
        XCTAssertFalse(named("audit-more").exists, "nothing is before that")
    }
}
