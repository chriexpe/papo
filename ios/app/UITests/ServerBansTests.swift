//! Someone who owns their server: they look at who is on it, and ban somebody for a while.

import XCTest

@MainActor final class ServerBansTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testTheOwnerBansSomebodyForAWhile() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await openSettings(of: server, at: "People")

        let person = row("server-person", saying: LoopbackServer.introduced)
        try see("who is on the server", person)
        person.tap()
        try see("their profile", named("panel-close"))
        closePanel()

        searchMembers(for: "@member-00001")
        expect("nobody else is listed") {
            app.descendants(matching: .any).matching(identifier: "server-person").count == 1
        }
        named("ban").tap()
        try see("whether to ban them", named("confirmation-action"))
        named("confirmation-action").tap()
        XCTAssert(named("unban").waitForExistence(timeout: patience), "they are banned")
        keep("somebody is banned")
        named("unban").tap()
        XCTAssert(named("ban").waitForExistence(timeout: patience), "they may come back")
        XCTAssertFalse(named("try-again").exists, "the server took both")
    }
}
