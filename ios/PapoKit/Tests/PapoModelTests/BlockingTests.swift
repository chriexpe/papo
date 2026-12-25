import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct BlockingTests {
    @Test(.timeLimit(.minutes(1)))
    func aBlockedPersonLeavesDirectAtOnce() async throws {
        try await withProofServer { proof, session in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1, 2])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { direct.ids == ids }
                #expect(!account.blocks.contains(member))

                try await direct.list.setBlocked(true, member, by: account)
                #expect(account.blocks.contains(member) && !account.blocks.isChanging(member))
                try await eventually { direct.ids == [ids[1]] }
                #expect(account.blocks.contains(member))
                // The people of the server keep them, which is the way to take it back.
                #expect(account.people[member] != nil)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnblockBringsBackAConversationThatTheServerHid() async throws {
        try await withProofServer { proof, session in
            _ = try await proof.setDirectConversations(server: .primary, members: [1])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 1)
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { !direct.ids.isEmpty }
                try await direct.list.setBlocked(true, member, by: account)
                _ = try await proof.setDirectConversations(server: .primary, members: [])
                try await eventually { direct.ids.isEmpty }

                try await direct.list.setBlocked(false, member, by: account)
                #expect(!account.blocks.contains(member))
                #expect(direct.list.conversations.map(\.userId) == [member])
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func somethingThatHappensMeanwhileDoesNotKeepTheConversationInTheList() async throws {
        try await withProofServer { proof, session in
            _ = try await proof.setDirectConversations(server: .primary, members: [1])
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { !direct.ids.isEmpty }
                let hold = try await proof.holdDirectConversations(server: .primary)
                let blocking = Task {
                    try await direct.list.setBlocked(true, member, by: account)
                }
                try await hold.started()
                try await proof.renameFirstChannel(of: account)
                hold.release()
                try await blocking.value
                try await eventually { direct.ids.isEmpty }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnblockStartsNoConversationThatNobodyHad() async throws {
        try await withProofServer { proof, session in
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await direct.list.setBlocked(true, member, by: account)
                try await direct.list.setBlocked(false, member, by: account)
                #expect(!account.blocks.contains(member))
                try await proof.refuseNextDirectConversation(server: .primary)
                // Still waiting for whoever asks first, so the unblock did not ask.
                await #expect(throws: OpeningDirectFailure.refused) {
                    try await direct.list.open(with: member, from: session)
                }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnblockCountsEvenWhenTheOtherPersonStillBlocks() async throws {
        try await withProofServer { proof, session in
            _ = try await proof.setDirectConversations(server: .primary, members: [1])
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { !direct.ids.isEmpty }
                try await direct.list.setBlocked(true, member, by: account)
                _ = try await proof.setDirectConversations(server: .primary, members: [])
                try await eventually { direct.ids.isEmpty }
                try await proof.refuseNextDirectConversation(server: .primary)
                try await direct.list.setBlocked(false, member, by: account)
                #expect(!account.blocks.contains(member) && direct.ids.isEmpty)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anUnblockSaysWhenTheConversationDoesNotComeBack() async throws {
        try await withProofServer { proof, session in
            _ = try await proof.setDirectConversations(server: .primary, members: [1])
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                let deaf = DirectList()
                let listening = Task { await deaf.follow(direct.accounts) }
                try await eventually { !deaf.conversations.isEmpty }
                try await deaf.setBlocked(true, member, by: account)
                _ = try await proof.setDirectConversations(server: .primary, members: [])
                try await eventually { deaf.conversations.isEmpty }
                // From here on it hears of nothing that is listed.
                listening.cancel()
                await listening.value
                await #expect(throws: OpeningDirectFailure.failed) {
                    try await deaf.setBlocked(
                        false, member, by: account, within: .milliseconds(50))
                }
                #expect(!account.blocks.contains(member) && !account.blocks.isChanging(member))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoeverIsBlockedIsListedByNameUntilTheUnblock() async throws {
        try await withProofServer { proof, session in
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                #expect(account.blocks.members.isEmpty)
                try await direct.list.setBlocked(true, member, by: account)
                try await eventually {
                    account.blocks.members.map(\.username) == ["member-00001"]
                }
                try await direct.list.setBlocked(false, member, by: account)
                #expect(account.blocks.members.isEmpty)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBlockThatTheServerDoesNotTakeChangesNothing() async throws {
        try await withProofServer { proof, session in
            try await withDirect(proof) { direct in
                let (account, _) = try await direct.account(of: session)
                let nobody = "00000000-0000-4000-8000-00000000dead"
                await #expect(throws: FfiOperationError.self) {
                    try await direct.list.setBlocked(true, nobody, by: account)
                }
                #expect(!account.blocks.contains(nobody) && !account.blocks.isChanging(nobody))
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBlockIsKnownToAnAccountThatOpensLater() async throws {
        try await withProofServer { proof, session in
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await direct.list.setBlocked(true, member, by: account)
            }
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { account.blocks.contains(member) }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theOpenConversationClosesWithTheBlockAndReturnsWithTheUnblock() async throws {
        try await withProofServer { proof, session in
            let ids = try await proof.setDirectConversations(server: .primary, members: [1])
            _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 3)
            try await withDirect(proof) { direct in
                let (account, member) = try await direct.account(of: session)
                try await eventually { !direct.ids.isEmpty }
                try await withVisit(session, ids[0]) { visit, _ in
                    @MainActor func content() -> ConversationContent {
                        visit.content(during: nil, isListed: !direct.ids.isEmpty)
                    }
                    try await eventually { content() == .messages }

                    try await direct.list.setBlocked(true, member, by: account)
                    try await eventually { content() != .messages }
                    #expect(content() == .closed(.permissionDenied))

                    try await direct.list.setBlocked(false, member, by: account)
                    try await eventually { !direct.ids.isEmpty }
                    visit.listedAgain()
                    try await eventually { content() == .messages }
                }
            }
        }
    }
}
