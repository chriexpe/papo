//! The way through the settings: from your picture to a page, by its name and by the search.

import XCTest

@MainActor final class SettingsTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testSettingsAreFoundAndKept() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        app.launch()
        try signIn(at: server)

        try see("your picture in the pill", named("you"))
        named("you").tap()
        try see("you", row("settings-place", saying: "Conversations"))
        XCTAssert(
            row("profile", saying: "@" + LoopbackServer.username).exists, "it says who you are")
        try turnOffTheHourglass()
        try findTheHourglass()
        named("back").tap()
        try see("channels again", named("channel-row"))
    }

    private func turnOffTheHourglass() throws {
        row("settings-place", saying: "Conversations").tap()
        try see("settings of the conversations", hourglass)
        XCTAssertEqual(hourglass.value as? String, "1", "it is on at first")
        // The middle of the row is its name, which turns nothing.
        hourglass.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        expect("it is off") { hourglass.value as? String == "0" }
        named("back").tap()
    }

    private func findTheHourglass() throws {
        try see("you again", named("settings-search"))
        write("hourglass", in: named("settings-search"))
        let found = row("found-setting", saying: "Unread hourglass")
        try see("found setting", found)
        found.tap()
        try see("the setting that was found", hourglass)
        XCTAssertEqual(hourglass.value as? String, "0", "it is still off")
        named("back").tap()
        try see("what was found, again", found)
        named("settings-search-clear").tap()
        // The keyboard still covers what is further down.
        try see("everything again", row("settings-place", saying: "Privacy and security"))
    }

    private var hourglass: XCUIElement {
        app.switches["Unread hourglass, Blocks of skipped messages"]
    }
}
