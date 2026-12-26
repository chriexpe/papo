//! Someone who owns their server: they find its settings in its menu, give it another name, and look at
//! what closing it to strangers would do.

import XCTest

@MainActor final class ServerSettingsTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testTheOwnerChangesTheServer() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.makeOwner()

        app.launch()
        try signIn(at: server)
        try openTheSettings()
        try giveItAName()
        try lookAtClosingIt()
        named("back").tap()
        try see("the settings with the new name", app.staticTexts["The Bakery"].firstMatch)
    }

    private func openTheSettings() throws {
        named("server-options").tap()
        let settings = app.buttons["Server settings"].firstMatch
        try see("what can be done with the server", settings)
        settings.tap()
        try see("the settings of the server", named("managing-page"))
        named("managing-page").tap()
        try see("name, picture and access", named("server-row-name"))
    }

    private func giveItAName() throws {
        named("server-row-name").tap()
        let field = named("server-name")
        try see("the name of the server", field)
        field.tap()
        let old = field.value as? String ?? ""
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        app.typeText("The Bakery")
        keep("a new name")
        named("save-server-name").tap()
        XCTAssert(
            row("server-row-name", saying: "The Bakery").waitForExistence(timeout: patience),
            "the server has the name")
    }

    private func lookAtClosingIt() throws {
        named("server-access").tap()
        let closed = app.buttons["Private"].firstMatch
        try see("who may join", closed)
        closed.tap()
        try see("a password for the server", named("server-new-password"))
        write("Short", in: named("server-new-password"))
        named("save-server-password").tap()
        XCTAssert(named("server-new-password").exists, "a weak password is not taken")
        keep("a password that is too weak")
        closePanel()
        XCTAssertFalse(named("server-password").exists, "the server is as open as before")
    }
}
