import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// The search over all places as the app has it, on the first server.
@MainActor
private struct Places {
    let proof: FfiProductionProof
    let direct: Direct
    let shown: ShownServer
    let search: PlaceSearch

    func type(_ words: String) {
        search.write(SearchText(filters: search.text.filters, typing: words))
    }

    /// Waits for both the names and the messages that belong to what was written last.
    func answered(line: Int = #line) async throws {
        try await eventually(line: line) {
            search.names.answered == NameQuestion(search.text)
                && search.messages?.lookingUp == nil && search.messages?.found.asking == nil
        }
    }

    var channels: [String?] { search.names.channels.map(\.name) }
    var people: [String] { search.names.people.map(\.name) }

    func asked() async throws -> [String?] {
        try await proof.takeSearchRequests(server: .primary).map(\.text)
    }
}

@MainActor
private func withPlaces(
    members: UInt32 = 3, body: @MainActor (Places) async throws -> Void
) async throws {
    try await withProofServer(members: members) { proof, session in
        try await withDirect(proof) { direct in
            let shown = ShownServer(client: try proof.client(), accounts: direct.accounts)
            let search = PlaceSearch(
                accounts: direct.accounts, open: direct.open, direct: direct.list, shown: shown,
                language: .english, timeZone: .gmt, pause: .zero,
                now: { Date(timeIntervalSince1970: 1_798_200_000) })
            let following = Task { await search.follow() }
            _ = try await direct.account(of: session)
            try await eventually {
                search.account?.channels.isLoaded == true && search.messages?.offer != nil
            }
            search.show()
            try await body(Places(proof: proof, direct: direct, shown: shown, search: search))
            following.cancel()
            await following.value
        }
    }
}

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct PlaceSearchTests {
    @Test(.timeLimit(.minutes(1)))
    func oneTextFindsChannelsPeopleAndMessages() async throws {
        try await withPlaces { places in
            places.type("no such thing")
            #expect(!places.search.findsNothing)
            try await places.answered()
            #expect(places.search.findsNothing)

            let messages = try await places.proof.prepareSearch(
                server: .primary, channel: 0, count: 2)
            places.type("0001")
            try await places.answered()
            #expect(places.channels == ["boundary-channel-0001"])
            #expect(places.people == ["member-00001"])
            #expect(places.search.messages?.found.hits.map(\.id) == messages.reversed())
            #expect(try await places.asked() == ["no such thing", "0001"])
            #expect(!places.search.findsNothing)

            places.type("boundary")
            try await places.answered()
            // The SDK finds no voice channel by its name.
            #expect(places.channels.last == "boundary-voice" && places.channels.count == 4)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func howATextBeginsSaysWhatIsLookedFor() async throws {
        try await withPlaces { places in
            places.type("#0001")
            try await places.answered()
            #expect(places.channels == ["boundary-channel-0001"] && places.people.isEmpty)
            places.type("# voice")
            try await places.answered()
            #expect(places.channels == ["boundary-voice"])
            places.type("@")
            try await places.answered()
            #expect(places.channels.isEmpty && places.people.count == 3)
            places.type("@nobody")
            try await places.answered()
            #expect(places.search.findsNothing)
            #expect(try await places.asked() == [])

            // Only messages have filters. Their own words say that there are none.
            places.type("from:@member-00001 0001")
            try await places.answered()
            #expect(places.search.text.filters.count == 1 && places.search.names.isEmpty)
            #expect(places.search.messages?.found.content == .noMatches)
            #expect(places.search.isOnlyForMessages && !places.search.findsNothing)
            #expect(try await places.asked() == ["0001"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationIsFoundOnAnyServerAndAPersonOnlyOnTheOneThatShows() async throws {
        try await withPlaces { places in
            let here = try await places.proof.setDirectConversations(
                server: .primary, members: [2])
            let there = try await places.proof.setDirectConversations(
                server: .secondary, members: [1])
            _ = try await places.proof.login(server: .secondary)
            places.type("member")
            try await eventually { places.search.names.people.count == 4 }
            let people = places.search.names.people
            #expect(people.map(\.channelId) == [here[0], there[0], nil, nil])
            #expect(
                places.people == ["member-00002", "member-00001", "member-00000", "member-00001"])
            let servers = people.map(\.account.serverId)
            #expect(servers[1] != servers[0] && servers[2] == servers[0])
            // Nor are its channels.
            places.type("0001")
            try await places.answered()
            #expect(places.channels.count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theTextStaysWhileAResultIsLookedAtAndGoesWithTheSearch() async throws {
        try await withPlaces { places in
            _ = try await places.proof.prepareSearch(server: .primary, channel: 0, count: 2)
            places.type("from:@member-00000 0001")
            try await places.answered()
            let text = places.search.text

            places.search.leaveForResult()
            // iOS empties the field of a search that it puts away.
            places.search.write(SearchText(typing: ""))
            #expect(places.search.text == text && places.search.fieldText.isEmpty)
            places.search.show()
            #expect(places.search.fieldText == text && text.filters.count == 1)
            // The field reports what it was given.
            places.search.write(text)
            #expect(places.search.messages?.found.hits.count == 2)
            #expect(try await places.asked() == ["0001"])

            places.search.close()
            places.search.show()
            #expect(places.search.text.isEmpty)
            #expect(places.search.messages?.found.content == .nothing)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onAnotherServerTheWordsStayAndTheFiltersGo() async throws {
        try await withPlaces { places in
            let other = try await places.proof.login(server: .secondary).account()
            places.type("from:@member-00001 0001")
            try await places.answered()
            #expect(places.search.text.filters.count == 1)

            places.shown.show(other.serverId)
            try await eventually { places.search.account?.id == other }
            #expect(places.search.text == SearchText(typing: "0001"))
            try await eventually { places.channels == ["boundary-channel-0001"] }
            try await places.answered()
            let asked = try await places.proof.takeSearchRequests(server: .secondary)
            #expect(asked.map(\.text) == ["0001"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutAnAccountThereConversationsElsewhereAreStillFound() async throws {
        try await withPlaces { places in
            _ = try await places.proof.setDirectConversations(server: .secondary, members: [1])
            _ = try await places.proof.login(server: .secondary)
            places.type("member")
            try await eventually { places.search.names.people.contains { $0.channelId != nil } }
            let first = try #require(places.search.account)
            try await places.proof.client().removeAccount(account: first.id)
            try await eventually { places.search.messages == nil }
            #expect(places.search.text == SearchText(typing: "member"))
            try await eventually { places.people == ["member-00001"] }
            places.type("nobody")
            try await eventually { places.search.findsNothing }
            // Only messages could have this, and there are none to search.
            places.type("from:member-00001")
            #expect(places.search.isOnlyForMessages && places.search.findsNothing)
        }
    }
}
