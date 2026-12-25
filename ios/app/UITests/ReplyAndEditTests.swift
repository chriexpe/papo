//! What a person does with messages that are there: they answer one without notifying its author, and
//! then correct their answer.

import XCTest

@MainActor final class ReplyAndEditTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAMessageIsAnsweredAndTheAnswerCorrected() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let words = "That works for me"
        let correction = ", but only on Friday"

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))

        try choose("Reply", in: "menu of a message", of: message(server.newestMessage))
        try see("answering", named("reply-bar"))
        try see("switch to notify the author", named("reply-mention"))
        named("reply-mention").tap()
        keep("author not notified")
        type(words)
        try see("answer written", named("send"))
        named("send").tap()
        try see("answer sent", message(words))
        XCTAssert(named("reply-bar").waitForNonExistence(timeout: patience), "the reply ends")
        // The line under it goes once the server has the message, which can be edited from then on.
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the answer arrives")
        XCTAssert(named("open-original").exists, "the answer shows what it answers")
        expectAboveTheField(message(words))
        XCTAssertFalse(named("new-messages").exists, "nothing is new about an own message")

        try choose("Edit", in: "menu of an own message", of: message(words))
        try see("editing", named("save-edit"))
        XCTAssert(named("edit-bar").exists, "the field says that it edits")
        // The caret is behind the text.
        type(correction)
        keep("correction written")
        named("save-edit").tap()
        try see("answer corrected", message(words + correction))
        XCTAssert(named("save-edit").waitForNonExistence(timeout: patience), "the edit ends")
        XCTAssertFalse(named("change-failed").exists, "the server takes the edit")
        keep("answer corrected and nothing written")
    }

    /// Into the field that has the focus: choosing "Reply" or "Edit" gives it to the message's. When
    /// that fails, the journey goes on by hand, so that there are pictures of the rest.
    private func type(_ text: String) {
        if !app.keyboards.firstMatch.waitForExistence(timeout: 20) {
            keep("no keyboard by itself")
            XCTFail("the keyboard opens by itself")
            named("message").tap()
            XCTAssert(
                app.keyboards.firstMatch.waitForExistence(timeout: patience), "the keyboard opens")
        }
        app.typeText(text)
    }
}
