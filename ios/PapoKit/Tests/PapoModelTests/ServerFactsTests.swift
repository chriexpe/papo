import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct ServerFactsTests {
    @Test(.timeLimit(.minutes(1)))
    func aServerTellsItsNameAndHowManyPeopleItHas() async throws {
        try await withProofServer { proof, session in
            let facts = ServerFacts()
            let following = Task { try await facts.follow(session) }
            try await eventually { facts.onlineCount != nil && facts.connection == .online }
            #expect(facts.server?.name?.isEmpty == false)
            let people = try #require(facts.peopleCount)
            #expect(facts.onlineCount! <= people)

            _ = try await proof.addMember(server: .primary, index: 0)
            try await eventually { facts.peopleCount == people + 1 }

            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutAConnectionItIsNotKnownWhoIsOnline() async throws {
        try await withProofServer { proof, session in
            let facts = ServerFacts()
            let following = Task { try await facts.follow(session) }
            try await eventually { facts.onlineCount != nil }

            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            try await eventually { facts.connection != .online && facts.onlineCount == nil }
            #expect(facts.peopleCount != nil)
            #expect(facts.server?.name != nil)

            following.cancel()
            try await following.value
        }
    }
}
