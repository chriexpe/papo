//! What a person does to send a card that they write themselves: they mistype its link and are told, look
//! at how it will look, send it, and change it when it was sent.

import XCTest

@MainActor final class CardWritingTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testACardIsWrittenSentAndChanged() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))

        try choose("Embed", in: "places to attach from", of: named("attach"))
        try see("empty card", field("Title"))
        write("Bread on Sunday", in: field("Title"))
        write("Bring your own butter.", in: field("Description"))
        write("bread", in: field("Link URL"))
        keep("card with a broken link")
        named("apply-cards").tap()
        try see("told what is wrong", named("card-issue"))

        replaceText(of: field("Link URL"), with: "https://example.org/bread")
        app.typeText("\n")
        try addField()
        named("apply-cards").tap()
        try see("card goes with the message", named("cards-chip"))
        named("cards-chip").tap()
        try see("card once more", named("card-preview"))
        // Apple's own. What it is called differs between versions of iOS.
        app.navigationBars.buttons.matching(
            NSPredicate(format: "identifier == 'BackButton' OR label IN {'Custom embeds', 'Back'}")
        ).firstMatch.tap()
        try see("cards of the message", named("written-card"))
        closePanel()

        try see("ready to send", named("send"))
        named("send").tap()
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Bread on Sunday")).firstMatch
        XCTAssert(title.waitForExistence(timeout: patience), "the card is in the conversation")
        XCTAssert(named("cards-chip").waitForNonExistence(timeout: patience), "the field is empty")
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")
        keep("card sent")

        try choose("Edit embeds", in: "menu of the card", of: title)
        try see("card of the sent message", field("Title"))
        replaceText(of: field("Title"), with: "Bread on Monday")
        named("apply-cards").tap()
        XCTAssert(named("apply-cards").waitForNonExistence(timeout: patience), "the sheet closes")
        let changed = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Bread on Monday")).firstMatch
        XCTAssert(changed.waitForExistence(timeout: patience), "the card changes")
        XCTAssertFalse(named("change-failed").exists, "the server takes the change")
        keep("card changed")
    }

    /// One of the page of a card, by its name.
    private func field(_ name: String) -> XCUIElement {
        // One of several lines is a text view.
        let kinds = [XCUIElement.ElementType.textField, .textView].map { $0.rawValue }
        return app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "label == %@ AND (elementType == %lu OR elementType == %lu)", name,
                    kinds[0], kinds[1])
            ).firstMatch
    }

    private func addField() throws {
        let fields = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Fields (")).firstMatch
        scroll(to: fields, isBelow: true)
        try see("rest of the card", fields)
        fields.tap()
        scroll(to: named("add-field"), isBelow: true)
        named("add-field").tap()
        scroll(to: field("Field name"))
        write("Oven", in: field("Field name"))
        write("180 °C", in: field("Field value"))
        keep("card with a field")
    }
}
