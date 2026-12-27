//! Someone who may change the channels of their server: they make a category and a channel in it, drag another
//! one into the category, give it a name and a topic, choose who gets in, and delete it.

import PapoFFI
import XCTest

@MainActor final class ServerChannelsTests: Journey {
    private static let moved = "boundary-channel-0000"

    /// Needs a device on which the app has saved nothing yet.
    func testTheOwnerArrangesTheChannels() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.letTheOwnerArrangeChannels()

        app.launch()
        try signIn(at: server)
        try openTheChannels()
        try makeACategoryWithAChannel()
        try dragAChannelIntoIt()
        try await server.refuseNextChannelWords()
        try writeAboutTheChannel()
        try chooseWhoGetsIn()
        try deleteTheChannel()
        try lookAtChats()
    }

    private func managed(_ name: String) -> XCUIElement { row("managed-channel", saying: name) }

    /// Its name is also the beginning of the name of a channel.
    private var category: XCUIElement { row("managed-channel", saying: "Kitchen", "Category") }

    private func openTheChannels() throws {
        named("server-options").tap()
        let settings = app.buttons["Server settings"].firstMatch
        try see("what can be done with the server", settings)
        settings.tap()
        let page = row("managing-page", saying: "Channels")
        try see("the settings of the server", page)
        page.tap()
        try see("the channels", managed(Self.moved))
    }

    private func makeACategoryWithAChannel() throws {
        named("create-category").tap()
        try see("a new category", named("channel-name"))
        write("Kitchen", in: named("channel-name"))
        named("save-channel").tap()
        XCTAssert(category.waitForExistence(timeout: patience), "the category is there")

        named("create-channel").tap()
        try see("a new channel", named("channel-name"))
        write("Kitchen", in: named("channel-name"))
        choose("Voice channel", in: "channel-type")
        choose("Kitchen", in: "channel-category")
        named("save-channel").tap()
        try see("a name that is taken", named("feedback"))
        write(" radio", in: named("channel-name"))
        named("save-channel").tap()
        XCTAssert(
            managed("Kitchen radio").waitForExistence(timeout: patience), "the channel is there")
        expect("the channel is under its category") {
            managed("Kitchen radio").frame.minY > category.frame.minY
        }
        keep("a category with a channel")
    }

    private func dragAChannelIntoIt() throws {
        let channel = managed(Self.moved)
        let goal = category.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.9))
        channel.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            .press(forDuration: 1, thenDragTo: goal, withVelocity: .slow, thenHoldForDuration: 1)
        expect("the channel is right under the category") {
            channel.frame.minY > category.frame.minY
                && channel.frame.minY < managed("Kitchen radio").frame.minY
        }
        keep("a channel dragged into the category")
    }

    private func writeAboutTheChannel() throws {
        managed(Self.moved).tap()
        try see("the page of the channel", named("channel-row-name"))
        XCTAssert(named("channel-open").exists, "it is open to everyone")

        named("channel-row-topic").tap()
        try see("no topic yet", named("channel-topic"))
        write("What is in the oven", in: named("channel-topic"))
        keep("a topic")
        named("save-channel").tap()
        try see("a topic that the server did not take", named("try-again"))
        named("try-again").tap()
        XCTAssert(
            row("channel-row-topic", saying: "What is in the oven")
                .waitForExistence(timeout: patience), "the topic is there")

        named("channel-row-name").tap()
        try see("the name of the channel", named("channel-name"))
        replaceText(of: named("channel-name"), with: "orders")
        named("save-channel").tap()
        XCTAssert(
            row("channel-row-name", saying: "orders").waitForExistence(timeout: patience),
            "the channel has the name")
        keep("a channel with a topic")
    }

    private func chooseWhoGetsIn() throws {
        choose("Baker", in: "add-channel-role")
        let deleting = named("channel-right-delete")
        XCTAssert(deleting.waitForExistence(timeout: patience), "the role has its switches")
        XCTAssertFalse(named("channel-open").exists, "it is no longer open to everyone")
        scroll(to: deleting)
        turn(deleting, to: "1")
        keep("a channel for one role")

        let removal = named("remove-channel-role")
        scroll(to: removal, isBelow: true)
        removal.tap()
        try see("whether the role goes", named("confirmation-action"))
        named("confirmation-action").tap()
        XCTAssert(named("channel-open").waitForExistence(timeout: patience), "it is open again")
    }

    private func deleteTheChannel() throws {
        let deletion = named("delete-channel")
        scroll(to: deletion, isBelow: true)
        deletion.tap()
        try see("whether the channel goes", named("confirmation-action"))
        named("confirmation-action").tap()
        XCTAssert(
            named("create-channel").waitForExistence(timeout: patience),
            "the page of a channel that is gone closes")
        XCTAssert(managed("orders").waitForNonExistence(timeout: patience), "it is gone")
        keep("the channels without it")
    }

    private func lookAtChats() throws {
        named("back").tap()
        try see("the settings of the server again", named("managing-page"))
        named("back").tap()
        try see("the new channel in Chats", row("channel-row", saying: "Kitchen radio"))
        XCTAssertFalse(row("channel-row", saying: "orders").exists, "the deleted one is gone")
    }

    /// From the menu on a row or a field.
    private func choose(_ name: String, in identifier: String) {
        named(identifier).tap()
        let choice = app.buttons[name].firstMatch
        XCTAssert(choice.waitForExistence(timeout: patience), "\(name) can be chosen")
        keep("choices of \(identifier)")
        choice.tap()
    }
}

extension LoopbackServer {
    /// Makes the account the owner, gives the server two roles, and tells everybody of a channel that
    /// changes, as from the backend. The app hears of the roles when it signs in.
    fileprivate func letTheOwnerArrangeChannels() async throws {
        try await makeOwner()
        try await proof.setRoles(server: .primary, names: ["Baker", "Guest"])
        try await proof.announceChannels(server: .primary)
    }

    /// Does not take the next name or topic of the first channel.
    fileprivate func refuseNextChannelWords() async throws {
        try await proof.failNextChannelChange(
            server: .primary, change: .words(channelId: proof.channelIds(server: .primary)[0]),
            status: 503)
    }
}
