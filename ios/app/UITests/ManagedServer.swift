//! What the loopback server has for the journeys of somebody who manages it: its emoji, its webhooks
//! and its audit log.

import PapoFFI
import UIKit
import XCTest

extension LoopbackServer {
    /// Who did only one thing, which is the oldest in the log that `leaveAnAuditLog` leaves.
    static let earlyMember = "member-00005"

    /// Gives the server these emoji, each a drawn picture. The app hears of them when it signs in.
    func addEmoji(named names: [String]) async throws {
        let colours: [UIColor] = [.systemOrange, .systemTeal, .systemPink, .systemGreen]
        let emoji = names.enumerated().map { place, name in
            FfiProofEmoji(
                name: name, format: "png",
                image: FfiProofPicture.drawn(
                    place, colours[place % colours.count], size: CGSize(width: 240, height: 240)
                ).bytes)
        }
        try await proof.setEmojis(server: .primary, emojis: emoji)
    }

    /// Does not delete the first of the emoji the next time.
    func refuseNextEmojiDeletion() async throws {
        try await proof.failNextServerRequest(
            server: .primary, request: .deleteEmoji(place: 0), status: 503)
    }

    /// Somebody made a webhook for the first channel.
    func leaveWebhook(named name: String) async throws {
        try await proof.setWebhooks(
            server: .primary, webhooks: [FfiProofWebhook(name: name, channel: 0)])
    }

    /// Does not revoke that webhook the next time.
    func refuseNextRevocation() async throws {
        try await proof.failNextServerRequest(
            server: .primary, request: .revokeWebhook(place: 0), status: 503)
    }

    /// Lets the log say what a few people did: a deleted message, an emoji and a ban just now, more
    /// messages than one page holds in the days before, and before them what `earlyMember` did.
    func leaveAnAuditLog() async throws {
        let now = Int64(Date.now.timeIntervalSince1970)
        func entry(
            _ action: String, minutesAgo: Int64, by actor: String, target: UInt32? = nil,
            channel: UInt32? = nil, name: String? = nil
        ) -> FfiProofAuditEntry {
            FfiProofAuditEntry(
                action: action, atUs: (now - minutesAgo * 60) * 1_000_000, actor: actor,
                target: target, channel: channel, name: name)
        }
        var entries = [
            entry("message.delete", minutesAgo: 2, by: "member-00002", channel: 0),
            entry("emoji.create", minutesAgo: 5, by: "member-00003", name: "oven"),
            entry("user.ban", minutesAgo: 9, by: "member-00003", target: 4),
        ]
        entries += (1...110).map { hours in
            entry("message.create", minutesAgo: hours * 60, by: "member-00001", channel: 1)
        }
        entries.append(
            entry(
                "channel.create", minutesAgo: 60 * 24 * 40, by: Self.earlyMember, channel: 2,
                name: Self.emptyChannel))
        try await proof.setAuditLog(server: .primary, entries: entries)
    }
}

extension Journey {
    /// Opens a page of the server's settings, from its channels.
    func openManagingPage(_ name: String) throws {
        named("server-options").tap()
        let settings = app.buttons["Server settings"].firstMatch
        try see("what can be done with the server", settings)
        settings.tap()
        try see("the settings of the server", row("managing-page", saying: name))
        row("managing-page", saying: name).tap()
    }

    /// Signs the owner in, and opens this page of the settings of their server.
    func openSettings(of server: LoopbackServer, at page: String) async throws {
        try await server.introducePeople()
        try await server.makeOwner()
        app.launch()
        try signIn(at: server)
        try openManagingPage(page)
    }

    func searchMembers(for words: String) {
        write(words, in: named("member-search"))
        // Without the keyboard there is room for who is found.
        app.typeText("\n")
    }

    /// Answers the question that stands before something is lost.
    func confirm(_ question: String) throws {
        try see(question, named("confirmation-action"))
        named("confirmation-action").tap()
        XCTAssert(
            named("confirmation-action").waitForNonExistence(timeout: patience),
            "the question goes away")
    }
}
