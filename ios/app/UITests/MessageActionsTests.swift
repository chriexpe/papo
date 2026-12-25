//! What a person does with a message by holding it, on the SDK's own server: they write one, copy it,
//! and delete it for everyone. Every stop leaves a picture and its elements, for whoever wants to
//! see how it looked. Nothing here judges that.

import XCTest

@MainActor final class MessageActionsTests: XCTestCase {
    private let app = XCUIApplication()
    /// Shared Macs take their time, above all over the first start and the first keyboard.
    private let patience: TimeInterval = 90

    /// Needs a device on which the app has saved nothing yet.
    func testAnOwnMessageIsCopiedAndThenDeleted() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let words = "This one is a slip"

        app.launch()
        try signIn(at: server)
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))
        write(words, in: named("message"))
        named("send").tap()
        try see("message sent", message(words))
        // The line under it goes once the server has the message, which can be deleted from then on.
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")

        try see("menu of an own message", of: message(words), with: app.buttons["Copy text"])
        app.buttons["Copy text"].tap()
        XCTAssert(
            app.buttons["Copy text"].waitForNonExistence(timeout: patience), "the menu closes")
        keep("message copied")

        try see("menu once more", of: message(words), with: app.buttons["Delete message"])
        app.buttons["Delete message"].tap()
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

    /// Whether a hold opens a menu that has `choice` in it. A busy Mac can miss one, so there are
    /// three.
    private func hold(_ element: XCUIElement, for choice: XCUIElement) -> Bool {
        for attempt in 1...3 {
            element.press(forDuration: 1)
            if choice.waitForExistence(timeout: 10) { return true }
            keep("no menu after hold \(attempt)")
        }
        return false
    }

    /// As the other `see`, for the menu that opens when `element` is held.
    private func see(
        _ stop: String, of element: XCUIElement, with choice: XCUIElement
    ) throws {
        guard hold(element, for: choice) else { throw NeverCame(stop: stop) }
        try see(stop, choice)
    }

    private func signIn(at server: LoopbackServer) throws {
        try see("no server yet", named("server-address"))
        write(server.address, in: named("server-address"))
        named("connect").tap()
        try see("server found", named("username"))
        write(LoopbackServer.username, in: named("username"))
        write(LoopbackServer.password, in: named("password"))
        // The button may be under the keyboard, whose own does the same.
        app.typeText("\n")
        XCTAssert(
            named("channel-row").waitForExistence(timeout: patience), "the account is let in")
        refuseToSaveThePassword()
        // The news that it worked lies over the title for a moment.
        XCTAssert(named("outcome").waitForNonExistence(timeout: patience), "the news goes away")
        try see("channels", named("channel-row"))
    }

    /// iOS asks whether to keep it, inside the app or over it, depending on its version. That can take
    /// a while, and then covers everything until it is answered.
    private func refuseToSaveThePassword() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let refusals = [app, system].map { $0.buttons["Not Now"] }
        let end = Date.now.addingTimeInterval(30)
        while Date.now < end {
            if let refusal = refusals.first(where: \.exists) { return refusal.tap() }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    private func write(_ text: String, in field: XCUIElement) {
        field.tap()
        XCTAssert(
            app.keyboards.firstMatch.waitForExistence(timeout: patience), "the keyboard opens")
        app.typeText(text)
    }

    /// Waits until `element` can be touched, and keeps what the screen shows by then. Without it the
    /// journey ends here.
    private func see(_ stop: String, _ element: XCUIElement) throws {
        guard element.waitForExistence(timeout: patience),
            element.wait(for: \.isHittable, toEqual: true, timeout: patience)
        else {
            keep("instead of " + stop)
            throw NeverCame(stop: stop)
        }
        keep(stop)
    }

    private struct NeverCame: Error {
        let stop: String
    }

    /// The first one with this accessibility identifier.
    private func named(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func message(_ beginning: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "message-text")
            .matching(NSPredicate(format: "label BEGINSWITH %@", beginning)).firstMatch
    }

    /// The field for a new message, once it holds `text`.
    private func pasted(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "message")
            .matching(NSPredicate(format: "value == %@", text)).firstMatch
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        let elements = XCTAttachment(string: app.debugDescription)
        elements.name = name + " (elements)"
        elements.lifetime = .keepAlways
        add(elements)
    }
}
