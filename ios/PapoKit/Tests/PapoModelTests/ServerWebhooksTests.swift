//! Making a webhook, changing and revoking it, and that its token is handed over once.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct ServerWebhooksTests {
    /// The webhooks post in the first channel.
    private func withWebhooks(
        _ names: [String],
        body: @MainActor (FfiProductionProof, ServerWebhooks, OpenAccount) async throws -> Void
    ) async throws {
        try await withProof { proof in
            try await proof.makeAccountOwner(server: .primary)
            try await proof.setWebhooks(names)
            let session = try await proof.login(server: .primary)
            try await session.online()
            let account = OpenAccount(session)
            try await body(proof, account.webhooks, account)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theyAreReadByTheirNames() async throws {
        try await withWebhooks(["Weather", "Builds"]) { proof, webhooks, _ in
            #expect(webhooks.reading == .unread)
            await webhooks.read()
            #expect(webhooks.reading == .read)
            #expect(webhooks.all.map(\.shownName) == ["Builds", "Weather"])
            #expect(webhooks.all[0].channelId == proof.channelIds(server: .primary)[0])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFailedReadingIsToldAndDoneAgain() async throws {
        try await withWebhooks(["Builds"]) { proof, webhooks, _ in
            try await proof.failNextServerRequest(
                server: .primary, request: .readWebhooks, status: 403)
            await webhooks.read()
            #expect(webhooks.reading == .failed)
            #expect(!webhooks.isGone("anything"))
            await webhooks.readFromTheStart()
            #expect(webhooks.reading == .read)

            // What is known stays when a later one fails.
            try await proof.failNextServerRequest(
                server: .primary, request: .readWebhooks, status: 403)
            await webhooks.read()
            #expect(webhooks.reading == .read && webhooks.all.count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewWebhookHandsItsTokenOverOnce() async throws {
        try await withWebhooks([]) { proof, webhooks, _ in
            await webhooks.read()
            let channel = proof.channelIds(server: .primary)[1]
            let id = try await webhooks.create(name: "Builds", channelId: channel)
            #expect(webhooks[id]?.channelId == channel)
            #expect(webhooks[id]?.shownName == "Builds")
            let hasToken = webhooks.takeToken(of: id)?.text.isEmpty == false
            #expect(hasToken)
            #expect(webhooks.takeToken(of: id) == nil)
            await webhooks.read()
            #expect(webhooks[id] != nil && webhooks.takeToken(of: id) == nil)
        }
    }

    @Test
    func aTokenIsNotWrittenWhereItIsDescribed() {
        let token = WebhookToken(Data("very-secret".utf8))
        var dumped = ""
        dump(token, to: &dumped)
        for text in ["\(token)", String(reflecting: token), dumped] {
            #expect(!text.contains("very-secret"))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEmptyNameShowsTheOneThatItWasMadeWith() async throws {
        try await withWebhooks(["Builds"]) { _, webhooks, _ in
            await webhooks.read()
            let id = try #require(webhooks.all[0].id)
            try await webhooks.carryOut(WebhookChange(.name("Night builds"), of: id))
            #expect(webhooks[id]?.shownName == "Night builds")
            #expect(webhooks[id]?.name == "Builds")
            try await webhooks.carryOut(WebhookChange(.name(""), of: id))
            #expect(webhooks[id]?.shownName == "Builds")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureComesAndGoes() async throws {
        try await withWebhooks(["Builds"]) { _, webhooks, account in
            await webhooks.read()
            let id = try #require(webhooks.all[0].id)
            let picture = FfiMediaSource.webhookAvatar(webhook: id)
            let file = Data.png(width: 200, height: 100) { x, y in .noise(x, y) }
            let chosen = try await account.session.choose(PickedFile(name: "a.png", bytes: file))
            let crop = PictureCrop(width: chosen.width, height: chosen.height, form: .fixed(1))
            try await webhooks.carryOut(WebhookChange(.picture(chosen, crop), of: id))
            #expect(try await !account.session.pictureData(picture).isEmpty)
            try await webhooks.carryOut(WebhookChange(.noPicture, of: id))
            try await eventually { (try? await account.session.pictureData(picture)) == nil }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedNameLeavesTheOldOne() async throws {
        try await withWebhooks(["Builds"]) { proof, webhooks, _ in
            await webhooks.read()
            let id = try #require(webhooks.all[0].id)
            try await proof.failNextServerRequest(
                server: .primary, request: .changeWebhook(place: 0), status: 403)
            await #expect(throws: FfiOperationError.self) {
                try await webhooks.carryOut(WebhookChange(.name("Other"), of: id))
            }
            #expect(webhooks[id]?.shownName == "Builds")
            #expect(!webhooks.isChanging(.init(.name, of: id)))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRevokedWebhookIsGone() async throws {
        try await withWebhooks(["Builds", "Weather"]) { proof, webhooks, _ in
            await webhooks.read()
            let id = try #require(webhooks.all[0].id)
            let hold = try await proof.holdServerRequest(
                server: .primary, request: .revokeWebhook(place: 0))
            let revoking = Task { try await webhooks.carryOut(WebhookChange(.revoke, of: id)) }
            try await hold.started()
            #expect(webhooks.isChanging(.init(.existence, of: id)))
            #expect(!webhooks.isGone(id))
            hold.release()
            try await revoking.value
            #expect(webhooks.isGone(id))
            #expect(webhooks.all.map(\.shownName) == ["Weather"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aWebhookThatSomebodyElseRevokedIsGoneHereToo() async throws {
        try await withWebhooks(["Builds", "Weather"]) { proof, webhooks, _ in
            await webhooks.read()
            let id = try #require(webhooks.all.last?.id)
            try await proof.setWebhooks(["Builds"])
            await #expect(throws: FfiOperationError.self) {
                try await webhooks.carryOut(WebhookChange(.name("Other"), of: id))
            }
            #expect(webhooks.isGone(id))
            // Which is what whoever revokes it wants.
            try await webhooks.carryOut(WebhookChange(.revoke, of: id))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aListFromBeforeAChangeDoesNotUndoIt() async throws {
        try await withWebhooks(["Builds"]) { proof, webhooks, _ in
            let hold = try await proof.holdServerRequest(server: .primary, request: .readWebhooks)
            let reading = Task { await webhooks.read() }
            try await hold.started()
            let channel = proof.channelIds(server: .primary)[0]
            let id = try await webhooks.create(name: "Weather", channelId: channel)
            hold.release()
            await reading.value
            #expect(webhooks[id] != nil)
            #expect(webhooks.all.count == 2)
        }
    }
}

extension FfiProductionProof {
    fileprivate func setWebhooks(_ names: [String]) async throws {
        try await setWebhooks(
            server: .primary, webhooks: names.map { FfiProofWebhook(name: $0, channel: 0) })
    }
}
