//! What a person does with a message by holding it: they write one, copy it, and delete it for
//! everyone.

import XCTest

@MainActor final class MessageActionsTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAnOwnMessageIsCopiedAndThenDeleted() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let words = "This one is a slip"

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))
        write(words, in: named("message"))
        named("send").tap()
        try see("message sent", message(words))
        // The line under it goes once the server has the message, which can be deleted from then on.
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")

        try choose("Copy text", in: "menu of an own message", of: message(words))
        keep("message copied")

        try choose("Delete message", in: "menu once more", of: message(words))
        try see("question before deleting", named("confirmation-action"))
        XCTAssert(named("message-to-delete").exists, "the question shows the message")
        named("confirmation-action").tap()
        XCTAssert(message(words).waitForNonExistence(timeout: patience), "the message goes")
        try see("message deleted", message(server.newestMessage))

        // Only pasting shows what was copied. The field's own menu is iOS's: when that does not
        // come, the pictures say so, and nothing about Papo is wrong.
        named("message").tap()
        guard hold(named("message"), for: app.menuItems["Paste"]) else { return }
        app.menuItems["Paste"].tap()
        XCTAssert(
            pasted(words).waitForExistence(timeout: patience), "the words were copied")
        keep("copied words pasted")
    }

    /// The field for a new message, once it holds `text`.
    private func pasted(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "message")
            .matching(NSPredicate(format: "value == %@", text)).firstMatch
    }
}
