//! A person cuts the beginning off a video before they send it. Without encoding it again it begins a
//! little earlier than they asked for, which the page says, so they have it encoded the next time. Then
//! they send all of it, made smaller.

import XCTest

@MainActor final class VideoEditingTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAVideoIsCutAndMadeSmaller() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try await server.receiveVideo()
        XCTAssert(
            named("video-poster").waitForExistence(timeout: patience), "its first picture shows")
        expectAboveTheField(named("video-poster"))
        keep("video")
        try keepTheVideo(named("video-poster"))
        // As it is copied first, which needs no encoder.
        try sendTheRest(saying: "From a keyframe on") {}
        try sendTheRest(saying: "From right there on") { try self.beginRightThere() }
        try sendItSmaller(saying: "All of it, but smaller")
    }

    /// Cuts the beginning off the video and sends what is left with these words.
    private func sendTheRest(saying words: String, choosing choose: () throws -> Void) throws {
        try writeWithTheVideo()
        try openEditor()
        try cutTheBeginningOff()
        try choose()
        listen()
        try saveChanges()
        XCTAssert(tile(0).label.contains("Trimmed"), "the tile says that it is cut")
        try sendVideo(saying: words)
    }

    /// Makes the video smaller and sends it with these words.
    private func sendItSmaller(saying words: String) throws {
        try writeWithTheVideo()
        try openEditor()
        let size = named("film-size")
        try see("ways to make it smaller", size)
        XCTAssert(named("film-outcome").label.contains("as it is"), "nothing is done to it yet")
        try pick("Fit to size", in: size)
        try see("sizes to fit", named("film-most"))
        try pick("Compact, smaller file", in: size)
        XCTAssert(
            named("film-most").waitForNonExistence(timeout: patience), "that needs no size")
        keep("smaller file")
        try saveChanges()
        // It says so only of what came out smaller: one that did not would go as it is.
        expect("the tile says that it is smaller", within: patience * 2) {
            self.tile(0).label.contains("Made smaller")
        }
        keep("smaller video in the message")
        try sendVideo(saying: words)
    }

    private func pick(_ choice: String, in menu: XCUIElement) throws {
        // The value is at the end of its row, and all of it opens the menu.
        menu.tap()
        let button = app.buttons[choice].firstMatch
        try see("menu with \(choice)", button)
        button.tap()
    }

    private func saveChanges() throws {
        named("save-edit").tap()
        XCTAssert(named("trim-start").waitForNonExistence(timeout: patience), "the editor closes")
        try see("options of the changed video", named("apply-options"))
        named("apply-options").tap()
        XCTAssert(
            named("apply-options").waitForNonExistence(timeout: patience), "the panel closes")
        try see("changed video in the message", tile(0))
    }

    private func sendVideo(saying words: String) throws {
        write(words, in: named("message"))
        named("send").tap()
        // The message stays in the field until the video is encoded.
        XCTAssert(
            message(words).waitForExistence(timeout: patience * 2), "the message leaves the field")
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the server has all of it")
        // The words tell this video from the ones before it.
        let sent = app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", words))
        let video = sent.buttons["video-poster"].firstMatch
        // Not whether it can be tapped, which iOS denies here although it can be.
        XCTAssert(video.waitForExistence(timeout: patience), "the changed video arrives")
        expectAboveTheField(video)
        keep("changed video arrived")
    }

    private func openEditor() throws {
        XCTAssert(
            tile(0).wait(for: \.isEnabled, toEqual: true, timeout: patience), "the video is there")
        tile(0).tap()
        try see("options of the video", named("edit-attachment"))
        named("edit-attachment").tap()
        try see("whole video", named("trim-start"))
        XCTAssertFalse(named("trim-note").label.contains("→"), "nothing is cut yet")
        XCTAssertFalse(named("cut-line").exists, "nothing is cut yet")
    }

    /// The video lasts fifteen seconds and can begin at every fifth.
    private func cutTheBeginningOff() throws {
        let start = named("trim-start").coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 160, dy: 0)))
        expect("the beginning is cut off") { self.named("trim-note").label.contains("→") }
        try see("where the video begins", named("cut-line"))
        XCTAssert(
            named("cut-line").label.contains("0:05"),
            "it says where the video begins: \(named("cut-line").label)")
        XCTAssert(named("cut-line").label.contains("keyframe"), "it says why")
        keep("beginning cut off")
    }

    /// Encodes it again when the message is sent.
    private func beginRightThere() throws {
        try see("offer to begin right there", named("cut-exactly"))
        // The switch is at the end of its row.
        named("cut-exactly").coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        expect("it begins right there") { self.named("cut-line").label.contains("Exact") }
        keep("cut exactly")
    }

    private func listen() {
        named("play-kept").tap()
        keep("kept part plays")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: patience), "it plays")
        app.buttons["Pause"].tap()
        XCTAssert(
            app.buttons["Play the kept part"].waitForExistence(timeout: patience), "it stops")
    }
}
