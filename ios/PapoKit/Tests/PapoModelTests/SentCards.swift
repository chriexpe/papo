//! Messages with a link and the card of its page that somebody else sent, for tests.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// Sends the link of a page of this kind to an open conversation and gives the message's row.
@MainActor
func withCard(
    _ kind: FfiProofLinkCard, pictures: [FfiProofPicture] = [],
    body: @MainActor (_ session: FfiSession, _ row: MessageRow) async throws -> Void
) async throws {
    try await withProofServer { proof, session in
        let channel = proof.channelIds(server: .primary)[0]
        try await session.withTimeline(channelId: channel) { timeline in
            let state = TimelineState()
            let following = Task { try await state.follow(timeline, of: session) }
            try await eventually { !state.messageIds.isEmpty }
            let id = try await proof.publishLinkCard(
                server: .primary, channel: 0, card: kind, pictures: pictures, face: .face)
            @MainActor func row() -> MessageRow? {
                state.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
            }
            // The card comes after its message.
            try await eventually { row()?.previews.isEmpty == false }
            try await body(session, #require(row()))
            following.cancel()
            try await following.value
        }
    }
}

extension Data {
    /// Stands for the picture of a site and of an author. The SDK does not look into it.
    static let face = Data("face".utf8)
}
