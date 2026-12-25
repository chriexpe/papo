//! A person's first visit, on the SDK's own server: they add it, sign in, read, send a message, and
//! find it again after the app was closed. Every stop leaves a picture and its elements, for whoever
//! wants to see how it looked. Nothing here judges that.

import XCTest

@MainActor final class FirstMessageTests: XCTestCase {
    private let app = XCUIApplication()
    /// Shared Macs take their time, above all over the first start and the first keyboard.
    private let patience: TimeInterval = 90

    /// Needs a device on which the app has saved nothing yet.
    func testTheFirstMessageIsThereAfterARestart() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        let newest = message(server.newestMessage)
        let words = "The kettle is on"

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))

        named("channel-row").tap()
        try see("conversation", newest)
        app.swipeDown()
        app.swipeDown()
        try see("older messages", named("way-down"))
        named("way-down").tap()
        try see("newest messages again", newest)

        write(words, in: named("message"))
        try see("message written", named("send"))
        named("send").tap()
        try see("message sent", message(words))
        // The line under it goes once the server has the message.
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")
        keep("message arrived")

        named("back").tap()
        let servers = app.tabBars.firstMatch.buttons["Servers"]
        try see("channels after writing", servers)
        servers.tap()
        try see("servers", named("server-row"))

        app.terminate()
        app.launch()
        try see("channels after a restart", named("channel-row"))
        named("channel-row").tap()
        try see("message after a restart", message(words))
    }

    private func signIn(at server: LoopbackServer) throws {
        try see("no server yet", named("server-address"))
        write(server.address, in: named("server-address"))
        keep("address written")
        named("connect").tap()
        try see("server found", named("username"))
        write(LoopbackServer.username, in: named("username"))
        write(LoopbackServer.password, in: named("password"))
        keep("account written")
        // The button may be under the keyboard, whose own does the same.
        app.typeText("\n")
        XCTAssert(
            named("channel-row").waitForExistence(timeout: patience), "the account is let in")
        refuseToSaveThePassword()
        // The news that it worked lies over the title for a moment.
        XCTAssert(named("outcome").waitForNonExistence(timeout: patience), "the news goes away")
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
