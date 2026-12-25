//! A person sends a photo: they pick two of those that every Simulator comes with, take one out
//! again, and send the other with a few words.

import XCTest

@MainActor final class SendingPhotosTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAPickedPhotoIsSentWithWords() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let words = "From the terrace"

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))

        named("attach").tap()
        try see("photo panel", named("panel-close"))
        XCTAssert(photo(0).waitForExistence(timeout: patience), "the picker shows photos")
        pullUpPanel()
        keep("photos to pick from")
        touch(photo(0))
        touch(photo(1))
        try see("two photos picked", named("add-photos"))
        named("add-photos").tap()
        try see("two photos in the message", tile(1))

        named("remove-attachment").tap()
        XCTAssert(tile(1).waitForNonExistence(timeout: patience), "one photo is taken out")
        try see("one photo in the message", tile(0))

        write(words, in: named("message"))
        try see("message written", named("send"))
        named("send").tap()
        try see("message sent", message(words))
        XCTAssertFalse(tile(0).exists, "the photo went off with the message")
        // The line under it goes once the server has the message and its photo.
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")
        // This server does not say what kind of file it was given, so the photo shows as a file.
        try see("photo arrived", named("message-file"))
        expectAboveTheField(named("message-file"))
    }

    /// Over the whole screen. At half height the picker's own buttons can lie over the first photos.
    private func pullUpPanel() {
        app.navigationBars["Photos and videos"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(
                forDuration: 0.1,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
    }

    /// One in Apple's picker, which names its cells differently from one iOS to the next.
    private func photo(_ index: Int) -> XCUIElement {
        app.images
            .matching(
                NSPredicate(
                    format: "identifier == %@ OR label BEGINSWITH 'Photo,'", "PXGGridLayout-Info")
            )
            .element(boundBy: index)
    }

    /// iOS 26 can call the photos untouchable although nothing covers them: another process draws them.
    private func touch(_ photo: XCUIElement) {
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// A file of the message being written.
    private func tile(_ index: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "attachment").element(boundBy: index)
    }
}
