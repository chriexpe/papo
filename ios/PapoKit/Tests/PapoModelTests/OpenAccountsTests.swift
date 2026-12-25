import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct OpenAccountsTests {
    @Test(.timeLimit(.minutes(1)))
    func aSignedInAccountIsOpenUntilItSignsOut() async throws {
        try await withProofServer { proof, session in
            let accounts = Accounts(client: try proof.client())
            let open = OpenAccounts()
            let following = Task { try await accounts.follow() }
            let opening = Task { await open.follow(accounts) }

            let id = session.account()
            try await eventually { open[id]?.channels.isLoaded == true }
            let account = try #require(open[id])
            try await eventually {
                account.facts.server != nil && account.people[id.userId] != nil
            }

            try await session.auth().logout()
            try await eventually { open[id] == nil }

            opening.cancel()
            await opening.value
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func messagesAreWaitedForUntilAllAreSentOrTheTimeIsOver() async throws {
        try await withProofServer { proof, session in
            let accounts = Accounts(client: try proof.client())
            let open = OpenAccounts()
            let following = Task { try await accounts.follow() }
            let opening = Task { await open.follow(accounts) }
            let id = session.account()
            try await eventually { open[id]?.facts.connection == .online }
            // Nothing is to be sent yet.
            await open.finishSending()

            let hold = try await proof.holdSend(server: .primary, channel: 0)
            let composer = try proof.composer(session)
            for name in ["a.jpg", "b.jpg"] {
                composer.attach(name)
                composer.send()
                await composer.saveNow()
            }
            // At once, as when the app is left. The second message may still be without its file.
            let finishing = Task { await open.finishSending() }
            try await hold.waitStarted()
            let outOfTime = Task { await open.finishSending() }
            outOfTime.cancel()
            await outOfTime.value
            #expect(open[id]?.outbox.hasWork == true)
            hold.release()
            await finishing.value
            #expect(open[id]?.outbox.hasWork == false)
            let sent = try await proof.requestCounts(server: .primary).outgoingRequests
            #expect(sent == 2)

            opening.cancel()
            await opening.value
            following.cancel()
            try await following.value
        }
    }

    /// The change is forgotten a moment after it failed, and only then the message goes.
    @Test(.timeLimit(.minutes(1)))
    func aMessageBehindAnEditOfADeletedOneIsWaitedFor() async throws {
        try await withProofServer { proof, session in
            let accounts = Accounts(client: try proof.client())
            let open = OpenAccounts()
            let following = Task { try await accounts.follow() }
            let opening = Task { await open.follow(accounts) }
            try await eventually { open[session.account()]?.facts.connection == .online }

            let gone = try #require(proof.messageIds(server: .primary, channel: 0).last)
            #expect(try await proof.deleteMessage(server: .primary, id: gone))
            let composer = try proof.composer(session)
            try await session.edit(
                messageId: gone, channelId: composer.channelId, text: "too late")
            composer.editText { $0.edit(to: "next") }
            composer.send()
            await composer.saveNow()
            await open.finishSending()
            let requests = try await proof.requestCounts(server: .primary).outgoingRequests
            #expect(requests == 2)

            opening.cancel()
            await opening.value
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingStaysOpenOnceFollowingEnds() async throws {
        try await withProofServer { proof, session in
            let accounts = Accounts(client: try proof.client())
            let open = OpenAccounts()
            let following = Task { try await accounts.follow() }
            let opening = Task { await open.follow(accounts) }
            try await eventually { open[session.account()] != nil }

            opening.cancel()
            await opening.value
            #expect(open[session.account()] == nil)

            following.cancel()
            try await following.value
        }
    }
}
