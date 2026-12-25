import PapoFFI
import Testing

@testable import PapoModel

/// The third channel of the server, where nobody wrote yet.
@MainActor
@Suite struct EmptyConversationTests {
    private func disconnect(_ session: FfiSession, _ proof: FfiProductionProof) async throws {
        var state: FfiConnectionState?
        let following = Task { try await follow(session.observeConnection()) { state = $0.state } }
        defer { following.cancel() }
        try await proof.setGatewayAvailable(server: .primary, available: false)
        try await proof.disconnectGateway(server: .primary)
        try await eventually { state?.trouble == .offline }
    }

    private func reconnect(_ session: FfiSession, _ proof: FfiProductionProof) async throws {
        try await proof.setGatewayAvailable(server: .primary, available: true)
        try session.reconnect()
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationWithNothingSavedIsNotCalledEmptyBeforeTheServerAnswers() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[2]
            try await disconnect(session, proof)
            _ = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
            try await withVisit(session, channel) { visit, _ in
                try await eventually { visit.stage != nil }
                #expect(visit.content(during: .offline, isListed: true) == .unreachable)
                #expect(visit.content(during: .reconnecting, isListed: true) == .opening)

                let page = try await proof.holdHistory(server: .primary, channel: 2)
                try await reconnect(session, proof)
                try await page.started()
                #expect(visit.content(during: nil, isListed: true) != .empty)
                page.release()
                try await eventually { visit.content(during: nil, isListed: true) == .messages }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEmptyConversationSaysSoOnceTheServerDidAndLoadsAllThatComesLater() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[2]
            try await disconnect(session, proof)
            try await withVisit(session, channel) { visit, screen in
                try await reconnect(session, proof)
                try await eventually { visit.content(during: nil, isListed: true) == .empty }

                try await disconnect(session, proof)
                #expect(visit.content(during: .offline, isListed: true) == .empty)
                let ids = try await proof.publishMessages(server: .primary, channel: 2, count: 50)
                try await reconnect(session, proof)
                try await eventually { visit.content(during: nil, isListed: true) == .messages }
                screen.scroll(to: .oldest)
                try await eventually { visit.stage?.window.timeline.messageIds == ids }
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aConversationWhoseLastMessageWasDeletedIsEmpty() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[2]
            let ids = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
            try await withVisit(session, channel) { visit, _ in
                try await eventually { visit.content(during: nil, isListed: true) == .messages }
                #expect(try await proof.deleteMessage(server: .primary, id: ids[0]))
                try await eventually { visit.content(during: nil, isListed: true) == .empty }
            }
        }
    }
}
