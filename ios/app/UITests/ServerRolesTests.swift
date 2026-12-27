//! Someone who owns their server: they make a role, change what another one gives and who has it, delete
//! it, and ban somebody for a while.

import XCTest

@MainActor final class ServerRolesTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testTheOwnerChangesTheRoles() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await openSettings(of: server, at: "Roles")

        try see("the roles", row("role", saying: "Bakers", "1 person"))
        try makeARole()
        try await changeAPermission(on: server)
        try giveItToSomebody()
        try deleteIt()
        try lookAtAnyColour()
    }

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

        search(for: "@member-00001")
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

    private func openSettings(of server: LoopbackServer, at page: String) async throws {
        try await server.introducePeople()
        try await server.makeOwner()
        app.launch()
        try signIn(at: server)
        named("server-options").tap()
        let settings = app.buttons["Server settings"].firstMatch
        try see("what can be done with the server", settings)
        settings.tap()
        try see("the settings of the server", row("managing-page", saying: page))
        row("managing-page", saying: page).tap()
    }

    private func makeARole() throws {
        named("create-role").tap()
        try see("what the role is called", named("role-name"))
        write("Millers", in: named("role-name"))
        named("save-role-name").tap()
        let role = row("role", saying: "Millers", "0 people")
        try see("the new role", role)
        role.tap()
        try see("a role that gives nothing", named("role-row-name"))
        let green = named("role-colour", labelled: "Green")
        green.tap()
        expect("the role is green") { green.isSelected && green.isEnabled }
        keep("a role with a colour")
        named("back").tap()
    }

    private func changeAPermission(on server: LoopbackServer) async throws {
        try see("the roles again", row("role", saying: "Bakers"))
        row("role", saying: "Bakers").tap()
        let control = row("role-permission", saying: "Manage channels")
        try see("what the other role gives", control)
        try await server.refuseNextChangeOfBakers()
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        try see("a change that the server refused", named("try-again"))
        XCTAssertEqual(control.value as? String, "0", "the switch went back")
        named("try-again").tap()
        expect("the server took it") { control.value as? String == "1" && control.isEnabled }
        XCTAssertFalse(named("try-again").exists, "nothing is left to try again")
    }

    private func giveItToSomebody() throws {
        let people = named("role-people")
        scroll(to: people, isBelow: true)
        people.tap()
        try see("who has the role", named("take-role"))
        search(for: "member-00002")
        XCTAssert(
            named("take-role").waitForNonExistence(timeout: patience), "nobody else is listed")
        XCTAssert(named("give-role").waitForExistence(timeout: patience), "somebody without it")
        named("give-role").tap()
        XCTAssert(named("take-role").waitForExistence(timeout: patience), "they have it")
        keep("somebody got the role")
        named("back").tap()
        XCTAssert(
            row("role-people", saying: "2 people").waitForExistence(timeout: patience),
            "the page of the role counts them")
    }

    private func deleteIt() throws {
        scroll(to: named("delete-role"), isBelow: true)
        named("delete-role").tap()
        try see("whether to delete the role", named("confirmation-action"))
        named("confirmation-action").tap()
        XCTAssert(
            row("role", saying: "Millers").waitForExistence(timeout: patience),
            "the page of the role closes")
        XCTAssert(
            row("role", saying: "Bakers").waitForNonExistence(timeout: patience), "it is gone")
        keep("the roles without it")
    }

    /// Looks at Apple's picker, whose elements belong to iOS, and closes it without a choice.
    private func lookAtAnyColour() throws {
        row("role", saying: "Millers").tap()
        let custom = named("role-colour", labelled: "Custom colour")
        XCTAssert(custom.waitForExistence(timeout: patience), "the colours of the role")
        named("role-colour", labelled: "Orange").swipeLeft()
        custom.tap()
        XCTAssert(
            app.buttons["Grid"].firstMatch.waitForExistence(timeout: patience),
            "Apple's colours are there")
        keep("any colour")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        try see("the role as before", named("role-row-name"))
        XCTAssertFalse(custom.isSelected, "looking changes nothing")
    }

    private func search(for words: String) {
        write(words, in: named("member-search"))
        // Without the keyboard there is room for who is found.
        app.typeText("\n")
    }
}
