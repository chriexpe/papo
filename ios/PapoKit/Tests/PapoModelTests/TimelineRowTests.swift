import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// Rows as the real SDK and its loopback server make them.
@MainActor
@Suite struct TimelineRowTests {
    private func withRows(
        body: @MainActor (FfiProductionProof, FfiSession, TimelineState) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                try await body(proof, session, state)
                following.cancel()
                try await following.value
            }
        }
    }

    private func newest(_ state: TimelineState) -> MessageRow? {
        state.image?.rows.last { $0.message != nil }?.message
    }

    @Test(.timeLimit(.minutes(1)))
    func aSentMessageKeepsItsWordsFromTheOutboxToTheServer() async throws {
        try await withRows { proof, session, state in
            let hold = try await proof.holdSend(server: .primary, channel: 0)
            let composer = try Composer(
                session: session, channelId: proof.channelIds(server: .primary)[0])
            composer.editText { $0.edit(to: "**hello**") }
            let original = try #require(newest(state))
            composer.reply(to: .init(messageId: original.id))
            composer.send()
            try await eventually { newest(state)?.pending != nil }
            let unsent = try #require(newest(state))
            #expect(unsent.isOwn && unsent.blocks.count == 1)
            #expect(unsent.reply?.messageId == original.id)

            hold.release()
            try await eventually { newest(state).map { $0.pending == nil } ?? false }
            let sent = try #require(newest(state))
            #expect(sent.isOwn && sent.blocks == unsent.blocks && sent.id != unsent.id)
            #expect(sent.sentAt != nil && sent.writer == unsent.writer)
            guard case .known = sent.reply?.original else {
                Issue.record("The original is on screen, so its reply knows it.")
                return
            }
            await composer.saveNow()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageSummedUpKeepsWhatItsSpoilersHide() async throws {
        try await withRows { proof, _, state in
            let id = try #require(newest(state)?.id)
            try await proof.editMessage(server: .primary, id: id, content: "it ends ||badly||")
            try await eventually { newest(state)?.isEdited == true }
            guard case .text(let parts)? = newest(state)?.snippet else {
                Issue.record("A message with text is summed up with its text.")
                return
            }
            let words = parts.words(MentionNames(names: [:], nobody: ""), spoiler: "…")
            #expect(words.hasPrefix("it ends ") && !words.contains("badly"))
        }
    }

    /// The row shows the new text already, and whoever hears it summed up is to hear the same.
    @Test(.timeLimit(.minutes(1)))
    func aMessageIsSummedUpWithAnEditThatIsOnItsWay() async throws {
        try await withRows { proof, session, state in
            let id = try #require(newest(state)?.id)
            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            try await session.edit(
                messageId: id, channelId: proof.channelIds(server: .primary)[0], text: "corrected")
            try await eventually { newest(state)?.edit == .underWay }
            guard case .text(let parts)? = newest(state)?.snippet else {
                Issue.record("A message with text is summed up with its text.")
                return
            }
            #expect(parts.words(MentionNames(names: [:], nobody: ""), spoiler: "…") == "corrected")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anEditOnTheServerChangesTheRow() async throws {
        try await withRows { proof, _, state in
            let before = try #require(newest(state))
            #expect(!before.isEdited)
            try await proof.editMessage(server: .primary, id: before.id, content: "changed")
            try await eventually { newest(state)?.isEdited == true }
            #expect(newest(state)?.blocks != before.blocks)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func everyAuthorOnScreenHasAName() async throws {
        try await withRows { _, session, state in
            let people = People()
            let following = Task { try await people.follow(session) }
            let authors = Set(
                (state.image?.rows ?? []).compactMap { row -> String? in
                    if case .person(let id) = row.message?.author { id } else { nil }
                })
            #expect(!authors.isEmpty)
            try await eventually { authors.allSatisfy { people.name(of: $0) != nil } }
            #expect(people["nobody"] == nil)
            following.cancel()
            try await following.value
        }
    }
}
