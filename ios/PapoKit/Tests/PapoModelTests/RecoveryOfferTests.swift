import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite(.serialized) struct RecoveryOfferTests {
    /// What an account that owns its server, or does not, can offer the server's member 1.
    private func withOffer(
        asOwner: Bool,
        body: @MainActor (FfiProductionProof, FfiSession, RecoveryOffer) async throws -> Void
    ) async throws {
        try await withProof { proof in
            if asOwner { try await proof.makeAccountOwner(server: .primary) }
            let session = try await proof.login(server: .primary)
            try await session.online()
            var member: String?
            try await eventually {
                member =
                    session.observeMembers().snapshot().items
                    .first { $0.username == "member-00001" }?.id
                return member != nil
            }
            let offer = RecoveryOffer(session: session, userId: try #require(member))
            let following = Task { try? await offer.follow() }
            defer { following.cancel() }
            try await body(proof, session, offer)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theOwnerMakesALinkAndANewOneInItsPlace() async throws {
        try await withOffer(asOwner: true) { _, _, offer in
            try await eventually { offer.isAllowed }
            #expect(offer.link == nil && !offer.isBusy)
            await offer.make()
            let first = try #require(offer.link)
            // The page that sets the password takes what the server gave out.
            #expect(RecoveryLink(first.address) != nil && first.end != nil)
            #expect(offer.problem == nil)

            await offer.make()
            #expect(offer.link?.address != first.address)
            var dumped = ""
            dump(offer.link, to: &dumped)
            #expect(!dumped.contains("passwordchange") && !"\(first)".contains("passwordchange"))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyElseMay() async throws {
        try await withOffer(asOwner: false) { _, session, offer in
            try await eventually {
                if case .available = session.observeAccountCapabilities().snapshot().server {
                    return true
                }
                return false
            }
            #expect(!offer.isAllowed)
            await offer.make()
            #expect(offer.problem == .failed && offer.link == nil && !offer.isBusy)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func withoutAConnectionNobodyKnowsWhoMay() async throws {
        try await withOffer(asOwner: true) { proof, _, offer in
            try await eventually { offer.isAllowed }
            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            try await eventually { !offer.isAllowed }
            try await proof.setGatewayAvailable(server: .primary, available: true)
            try await eventually(within: .seconds(30)) { offer.isAllowed }
        }
    }

    @Test func whatWentWrongIsSaid() {
        typealias Problem = RecoveryOffer.Problem
        let lost = FfiError.Request(reason: .transport)
        #expect(Problem(FfiOperationError.Unknown(reason: lost)) == .noAnswer)
        let unsent = FfiError.Request(reason: .notDispatched)
        #expect(Problem(FfiOperationError.Session(reason: unsent)) == .noAnswer)
        let often = FfiError.Request(reason: .problem(status: 429, kind: .rateLimited))
        #expect(Problem(FfiOperationError.Session(reason: often)) == .tooManyAttempts)
        #expect(Problem(FfiOperationError.InvalidData) == .failed)
    }
}
