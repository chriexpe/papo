import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct InboxTests {
    /// The account's notifications, followed as the app does.
    private func withInbox(
        _ session: FfiSession, body: @MainActor (Inbox) async throws -> Void
    ) async throws {
        let inbox = Inbox(session)
        let following = Task { try await inbox.follow() }
        try await eventually { inbox.isLoaded }
        try await body(inbox)
        following.cancel()
        try await following.value
    }

    // MARK: Reading

    @Test(.timeLimit(.minutes(1)))
    func aPageAfterAnotherLeadsBackToTheFirstNotification() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...130)
            try await withInbox(session) { inbox in
                #expect(inbox.texts == (31...130).reversed().map { "Number \($0)" })
                #expect(inbox.hasMore)

                await inbox.loadOlder()
                #expect(inbox.texts == (1...130).reversed().map { "Number \($0)" })
                #expect(!inbox.hasMore)

                // As many as there were, not only the first page.
                await inbox.reload()
                #expect(inbox.rows.count == 130)
                #expect(!inbox.hasMore)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNewConnectionBringsWhatCameMeanwhile() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...2)
            try await withInbox(session) { inbox in
                try await proof.setNotifications(server: .primary, minutes: 1...3)
                try await proof.disconnectGateway(server: .primary)
                try await eventually { inbox.texts == ["Number 3", "Number 2", "Number 1"] }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatCouldNotBeReadIsReadAgainOnRequest() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...130)
            try await withInbox(session) { inbox in
                try await proof.failNextNotifications(server: .primary)
                await inbox.loadOlder()
                #expect(inbox.missing == .older)
                #expect(inbox.rows.count == 100)
                await inbox.retry()
                #expect(inbox.missing == nil)
                #expect(inbox.rows.count == 130)

                try await proof.failNextNotifications(server: .primary)
                await inbox.reload()
                #expect(inbox.missing == .newest)
                #expect(inbox.rows.count == 130)
                await inbox.retry()
                #expect(inbox.missing == nil)
                #expect(!inbox.isReading)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func olderOnesDoNotHideThatTheNewestAreMissing() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...230)
            try await withInbox(session) { inbox in
                try await proof.failNextNotifications(server: .primary)
                await inbox.reload()
                await inbox.loadOlder()
                #expect(inbox.missing == .newest && inbox.rows.count == 200)

                try await proof.failNextNotifications(server: .primary)
                await inbox.loadOlder()
                #expect(inbox.missing == .newest && inbox.rows.count == 200)
                await inbox.retry()
                #expect(inbox.missing == nil && inbox.rows.count == 200)
            }
        }
    }

    // MARK: Marking as read

    @Test(.timeLimit(.minutes(1)))
    func onlyWhatWasAskedForIsMarked() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...3)
            try await withInbox(session) { inbox in
                try await inbox.markRead([inbox.rows[1].id])
                #expect(inbox.rows.map(\.isRead) == [false, true, false])
                // The server knows it too.
                await inbox.reload()
                #expect(inbox.rows.map(\.isRead) == [false, true, false])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFailureLeavesThemUnread() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...2)
            try await withInbox(session) { inbox in
                let all = Set(inbox.rows.map(\.id))
                try await proof.failNextNotificationMarking(server: .primary)
                await #expect(throws: (any Error).self) { try await inbox.markRead(all) }
                #expect(inbox.rows.map(\.isRead) == [false, false])
                try await inbox.markRead(all)
                #expect(inbox.rows.map(\.isRead) == [true, true])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatWasReadBeforeAReconnectCanStillBeMarked() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...2)
            // Without `follow`, which would read them again by itself.
            let inbox = Inbox(session)
            await inbox.reload()
            let before = session.generation()
            try await proof.disconnectGateway(server: .primary)
            try await eventually { session.generation() != before }
            try await session.online()

            try await inbox.markRead([inbox.rows[0].id])
            #expect(inbox.rows.map(\.isRead) == [true, false])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAnswerFromBeforeDoesNotMakeThemUnreadAgain() async throws {
        try await withProofServer { proof, session in
            try await proof.setNotifications(server: .primary, minutes: 1...1)
            try await withInbox(session) { inbox in
                let hold = try await proof.holdNotifications(server: .primary)
                let reloading = Task { await inbox.reload() }
                try await hold.started()
                #expect(inbox.isReading)
                let marking = Task { try await inbox.markRead([inbox.rows[0].id]) }
                hold.release()
                try await marking.value
                await reloading.value
                #expect(inbox.rows.map(\.isRead) == [true])
            }
        }
    }
}

extension Inbox {
    fileprivate var texts: [String] {
        rows.compactMap { $0.words(MentionNames(names: [:], nobody: ""), spoiler: "") }
    }
}
