//! A person writes a message whose words look in the field as they will once they are sent: bold, a
//! link, somebody's name and an emoji of the server's. They send it, and then add to it. Another text
//! they cut, take back and paste.

import XCTest

@MainActor final class WritingTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testWhatIsWrittenLooksAsItWillBeSent() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let ball = try XCTUnwrap(Data(base64Encoded: EmojiAndMentionTests.ball))
        try await server.addEmoji(ball, named: "jump")
        // The newest message begins with this person's name from then on.
        try await server.introducePeople()

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message("@" + LoopbackServer.introduced))

        let text = "Soup **now** and [here](https://a.example) @\(LoopbackServer.introduced) :jump:"
        try write()
        expectWritten(text)
        named("send").tap()
        let sent = message("Soup now and here")
        try see("message sent", sent)
        expectWritten("")
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")
        keep("message arrived")

        try add(", hot", to: sent, saying: text)
        cutTakeBackAndPaste()
    }

    private func write() throws {
        write("Soup **now** and ", in: named("message"))
        keep("bold in the field")
        app.typeText("[here](https://a.example) ")
        keep("link in the field")
        app.typeText("@li")
        let person = named("suggestion", labelled: LoopbackServer.introduced + ", @member-00001")
        try see("people offered", person)
        person.tap()
        let words = "Soup **now** and [here](https://a.example) @\(LoopbackServer.introduced) "
        expectWritten(words)
        keep("mention in the field")
        app.typeText(":jump:")
        expectWritten(words + ":jump:")
        // Its picture comes once it is loaded, and goes whole with one touch of the key.
        keep("emoji in the field")
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        expectWritten(words)
        app.typeText(":jump:")
        keep("emoji once more")
    }

    private func add(
        _ words: String, to message: XCUIElement, saying text: String
    ) throws {
        try choose(
            "Edit", in: "menu of an own message", of: message, at: Self.beginningOfWords)
        try see("editing", named("save-edit"))
        expectWritten(text)
        keep("message back in the field")
        // The caret is behind the text.
        XCTAssert(
            app.keyboards.firstMatch.waitForExistence(timeout: patience), "the keyboard opens")
        app.typeText(words)
        expectWritten(text + words)
        named("save-edit").tap()
        XCTAssert(named("save-edit").waitForNonExistence(timeout: patience), "the edit ends")
        XCTAssertFalse(named("change-failed").exists, "the server takes the edit")
        keep("message edited")
    }

    /// The emoji is a picture in the field, and its name wherever the text goes from there. The keys are
    /// those of a keyboard that is connected, so this comes last: the one on the screen can go away.
    private func cutTakeBackAndPaste() {
        let text = "Tea :jump: at five"
        write(text, in: named("message"))
        keep("text to cut")
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("x", modifierFlags: .command)
        expectWritten("")
        app.typeKey("z", modifierFlags: .command)
        expectWritten(text)
        keep("cut taken back")
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("x", modifierFlags: .command)
        expectWritten("")
        app.typeKey("v", modifierFlags: .command)
        expectWritten(text)
        keep("text pasted")
    }

    private func expectWritten(_ text: String) {
        let field = named("message")
        expect("the field says \(text)") { field.value as? String ?? "" == text }
    }
}
