//! What a person changes about themselves: whether they are there, their name and words, their photo and
//! their banner.

import XCTest

@MainActor final class ProfileChangeTests: Journey {
    /// Needs photos on the device, and that the app has saved nothing there yet.
    func testProfileFollowsEveryChange() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.tellOfOwnChanges()
        app.launch()
        try signIn(at: server)

        try see("your picture in the pill", named("you"))
        named("you").tap()
        try see("you, available", card("@" + LoopbackServer.username))
        app.buttons["Busy"].tap()
        expect("the card says that you are busy") { card("Busy").exists }
        keep("you, busy")
        card("Busy").tap()
        try see("your profile", profileRow("Display name"))

        try change("Display name", to: "Lia Moreau")
        expect("the card has the new name") { card("Lia Moreau").exists }
        try await server.refuseNextProfileText()
        try change("About you", to: "Bread first, then everything else.")
        try see("text that the server refused", named("try-again"))
        XCTAssert(profileRow("About you", "Not set").exists, "the old text is still there")
        named("try-again").tap()
        expect("the text is there") { profileRow("About you", "Bread first").exists }
        XCTAssertFalse(named("try-again").exists, "nothing is left to try again")
        try change("Typing phrase", to: "kneads the dough")
        expect("the row says what others see") {
            profileRow("Typing phrase", "Lia Moreau kneads the dough").exists
        }

        try changePhoto()
        try changeBanner()
    }

    private func changePhoto() throws {
        profileRow("Photo").tap()
        try see("where the photo can come from", app.buttons["Photos"])
        app.buttons["Photos"].tap()
        try takePicture(for: "Photo")
        let stage = named("crop-area")
        XCTAssertEqual(stage.value as? String, "100%", "the photo just covers its frame")
        stage.pinch(withScale: 2, velocity: 1)
        expect("the photo is larger") { stage.value as? String != "100%" }
        stage.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.7)).press(
            forDuration: 0.1,
            thenDragTo: stage.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)))
        named("rotate-picture").tap()
        keep("photo enlarged, moved and turned")
        savePicture()
        expect("the photo is no longer on its way") { profileRow("Photo").isEnabled }
        XCTAssertFalse(named("try-again").exists, "the server took the photo")
        keep("profile with a photo")
    }

    private func changeBanner() throws {
        // There is nothing to remove yet, and so no menu.
        profileRow("Banner").tap()
        try takePicture(for: "Banner")
        savePicture()
        expect("the banner is no longer on its way") { profileRow("Banner").isEnabled }
        keep("profile with a banner")
        profileRow("Banner").tap()
        let removal = app.buttons["Remove banner"]
        try see("what can be done with a banner", removal)
        removal.tap()
        expect("nothing is left to remove") {
            !removal.exists && profileRow("Banner").isEnabled
        }
        keep("profile without the banner")
    }

    /// The card on both pages.
    private func card(_ words: String) -> XCUIElement { row("profile", saying: words) }

    private func profileRow(_ name: String, _ words: String = "") -> XCUIElement {
        let rows = app.descendants(matching: .any).matching(identifier: "profile-row")
            .matching(NSPredicate(format: "label BEGINSWITH %@", name))
        guard !words.isEmpty else { return rows.firstMatch }
        return rows.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    private func change(_ text: String, to words: String) throws {
        profileRow(text).tap()
        try see("panel of “\(text)”", named("profile-text"))
        let top = named("panel-close").frame.minY
        write(words, in: named("profile-text"))
        XCTAssertGreaterThan(
            top, app.frame.height * 0.15, "the panel is only as high as its field")
        keep("“\(text)” written")
        named("save-text").tap()
        XCTAssert(
            named("save-text").waitForNonExistence(timeout: patience), "the panel closes")
    }

    private func takePicture(for name: String) throws {
        takePhoto(until: named("save-picture"))
        try see("“\(name)” behind its frame", named("crop-area"))
    }

    private func savePicture() {
        named("save-picture").tap()
        XCTAssert(
            named("save-picture").waitForNonExistence(timeout: patience), "the page closes")
    }
}
