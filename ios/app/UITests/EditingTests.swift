//! A person cuts a photo before they send it: another shape, turned, and with corners pulled by hand.
//! They look at it once more, find the cut as they left it, and send it.

import XCTest

@MainActor final class EditingTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAPhotoIsCutBeforeItIsSent() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))
        try openPhotoPanel()
        pickFirstPhoto()
        try see("photo picked", named("add-photos"))
        named("add-photos").tap()
        try see("photo in the message", tile(0))

        try openEditor()
        try cut()
        try findTheCutAgain()

        named("apply-options").tap()
        XCTAssert(
            named("apply-options").waitForNonExistence(timeout: patience), "the panel closes")
        try see("cut photo in the message", tile(0))
        XCTAssert(tile(0).label.contains("Edited"), "the tile says that it is cut")
        named("send").tap()
        // This server does not say what kind of file it was given, so the photo shows as a file.
        try see("cut photo arrived", named("message-file"))
    }

    private func openEditor() throws {
        XCTAssert(
            tile(0).wait(for: \.isEnabled, toEqual: true, timeout: patience), "the photo is there")
        tile(0).tap()
        try see("options of the photo", named("edit-attachment"))
        named("edit-attachment").tap()
        try see("editor", named("crop-area"))
    }

    private func cut() throws {
        let whole = size
        XCTAssertFalse(whole.contains("→"), "nothing is cut yet: \(whole)")

        choose("Square")
        expect("a square is cut out") { self.isSquare(self.size) }
        keep("square")
        choose("16:9")
        keep("wide")
        named("rotate-picture").tap()
        keep("turned")
        named("crop-area").pinch(withScale: 2, velocity: 2)
        keep("enlarged")
        named("reset-picture").tap()
        expect("the photo is whole again") { self.size == whole }

        choose("Free")
        keep("free")
        let before = size
        // From the photo's lower right corner towards its middle.
        let area = named("crop-area")
        let corner = area.coordinate(withNormalizedOffset: cornerOfTheFrame(in: area, whole))
        corner.press(
            forDuration: 0.1, thenDragTo: corner.withOffset(CGVector(dx: -90, dy: -50)))
        expect("the corner cuts") { self.size != before && self.size.contains("→") }
        keep("corner pulled")
    }

    /// Where the lower right corner of a frame around the whole photo is, which keeps 28 points from
    /// the edges.
    private func cornerOfTheFrame(in area: XCUIElement, _ whole: String) -> CGVector {
        let sides = numbers(in: whole)
        let stage = area.frame.size
        let width = min(stage.width - 56, (stage.height - 56) * sides[0] / sides[1])
        let height = width * sides[1] / sides[0]
        // A little inside, where the corner's mark is.
        return CGVector(
            dx: 0.5 + (width / 2 - 8) / stage.width, dy: 0.5 + (height / 2 - 8) / stage.height)
    }

    private func findTheCutAgain() throws {
        let cut = size
        named("save-picture").tap()
        XCTAssert(named("crop-area").waitForNonExistence(timeout: patience), "the editor closes")
        try see("options of the cut photo", named("edit-attachment"))
        named("edit-attachment").tap()
        try see("editor again", named("crop-area"))
        XCTAssertEqual(size, cut, "the cut is as it was left")
        named("panel-close").tap()
        XCTAssert(named("crop-area").waitForNonExistence(timeout: patience), "the editor closes")
    }

    private func choose(_ shape: String) { app.buttons[shape].firstMatch.tap() }

    /// In pixels, and after an arrow what is left.
    private var size: String { named("picture-size").label }

    private func isSquare(_ size: String) -> Bool {
        let sides = numbers(in: size).suffix(2)
        return size.contains("→") && sides.first == sides.last
    }

    private func numbers(in size: String) -> [Double] {
        size.split { !$0.isNumber }.compactMap { Double($0) }
    }
}
