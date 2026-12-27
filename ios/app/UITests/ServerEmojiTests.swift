//! Someone who looks after their server's emoji: they find one, add another from a photo under a name
//! that is still free, and delete one, which the server refuses at first.

import XCTest

@MainActor final class ServerEmojiTests: Journey {
    /// Needs photos on the device, and that the app has saved nothing there yet.
    func testTheOwnerAddsAndDeletesEmoji() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.makeOwner()
        try await server.addEmoji(named: ["bread", "oven", "oven_on", "whisk"])

        app.launch()
        try signIn(at: server)
        try openManagingPage("Emoji")
        try see("the emoji of the server", emoji("oven"))
        XCTAssert(count(4).exists, "the page says how many there are")

        findOne()
        try addOne()
        try await deleteOne(from: server)
    }

    private func findOne() {
        write("oven", in: named("server-emoji-search"))
        // Closes the keyboard.
        app.typeText("\n")
        expect("only what has it in its name is left") {
            !emoji("bread").exists && emoji("oven").exists && emoji("oven_on").exists
        }
        keep("two emoji found")
        named("server-emoji-search-clear").tap()
        XCTAssert(emoji("bread").waitForExistence(timeout: patience), "all are back")
    }

    private func addOne() throws {
        named("add-emoji").tap()
        try see("where the picture can come from", app.buttons["Photos"])
        app.buttons["Photos"].tap()
        takePhoto(until: named("save-picture"))
        try see("the picture behind its square", named("crop-area"))
        named("save-picture").tap()

        try see("a name for the emoji", named("emoji-name"))
        write("oven", in: named("emoji-name"))
        XCTAssert(
            named("feedback").waitForExistence(timeout: patience), "the name is taken already")
        keep("a name that is taken")
        named("save-emoji").tap()
        XCTAssert(named("emoji-name").exists, "it is not saved like this")
        app.typeText("_mitt")
        XCTAssert(named("feedback").waitForNonExistence(timeout: patience), "this one is free")
        keep("a name that is free")
        named("save-emoji").tap()
        XCTAssert(
            named("save-emoji").waitForNonExistence(timeout: patience), "the panel closes")
        try see("the new emoji", emoji("oven_mitt"))
        XCTAssert(count(5).exists, "there is one more")
    }

    private func deleteOne(from server: LoopbackServer) async throws {
        try await server.refuseNextEmojiDeletion()
        emoji("bread").tap()
        try confirm("before an emoji is deleted")
        try see("an emoji that the server kept", named("try-again"))
        XCTAssert(emoji("bread").exists, "it is still there")
        named("try-again").tap()
        XCTAssert(emoji("bread").waitForNonExistence(timeout: patience), "it is gone")
        XCTAssertFalse(named("try-again").exists, "nothing is left to try again")
        keep("one emoji less")
    }

    private func emoji(_ name: String) -> XCUIElement {
        named("server-emoji", labelled: "Delete :\(name):")
    }

    private func count(_ number: Int) -> XCUIElement {
        row("server-emoji-count", saying: "\(number)")
    }
}
