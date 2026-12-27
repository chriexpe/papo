//! Someone who owns their server: they find its settings in its menu, give it another name, and close it
//! to strangers, which signs them out with everybody else.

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
        row("managing-page", saying: "General").tap()
        try closeIt()
    }

    private func openTheSettings() throws {
        try openManagingPage("General")
        try see("name, picture and access", named("server-row-name"))
    }

    private func giveItAName() throws {
        named("server-row-name").tap()
        let field = named("server-name")
        try see("the name of the server", field)
        replaceText(of: field, with: "The Bakery")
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

    /// The server ends the session before it answers.
    private func closeIt() throws {
        try see("name, picture and access again", named("server-access"))
        named("server-access").tap()
        let closed = app.buttons["Private"].firstMatch
        try see("who may join from now on", closed)
        closed.tap()
        try see("the password for the server", named("server-new-password"))
        let password = "Bread-Before-Sunrise-5!"
        write(password, in: named("server-new-password"))
        // Return leads to the next field, and from the last one saves.
        app.typeText("\n")
        app.typeText(password + "\n")
        XCTAssert(
            named("server-new-password").waitForNonExistence(timeout: patience),
            "the panel closes")
        keep("the server has a password")
        XCTAssert(
            named("server-access").waitForNonExistence(timeout: patience),
            "the settings close with the session")
        refuseToSaveThePassword(within: 10)
        try see("signing in again", nextSignIn)
    }

    /// The server password comes first on a closed server that this device was never let in to.
    private var nextSignIn: XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier == %@ OR identifier == %@", "sign-in", "server-password")
        ).firstMatch
    }
}
