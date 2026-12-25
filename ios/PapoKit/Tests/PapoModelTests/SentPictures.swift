//! Messages with pictures that somebody else sent, for tests.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// Lets somebody send these pictures to an open conversation and gives the message's row.
@MainActor
func withPictures(
    _ pictures: [FfiProofPicture],
    body: @MainActor (FfiProductionProof, FfiSession, MessageRow) async throws -> Void
) async throws {
    try await withProofServer { proof, session in
        let channel = proof.channelIds(server: .primary)[0]
        try await session.withTimeline(channelId: channel) { timeline in
            let state = TimelineState()
            let following = Task { try await state.follow(timeline, of: session) }
            try await eventually { !state.messageIds.isEmpty }
            let id = try await proof.publishPictures(
                server: .primary, channel: 0, pictures: pictures)
            @MainActor func row() -> MessageRow? {
                state.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
            }
            try await eventually { row() != nil }
            try await body(proof, session, #require(row()))
            following.cancel()
            try await following.value
        }
    }
}

extension FfiProofPicture {
    /// One pixel, of which the server says that it is this large.
    static func test(
        _ name: String, width: UInt32 = 1200, height: UInt32 = 800, spoiler: Bool = false,
        mimeType: String = "image/png"
    ) -> FfiProofPicture {
        FfiProofPicture(
            name: name, mimeType: mimeType, widthPx: width, heightPx: height, spoiler: spoiler,
            bytes: .png)
    }
    /// A GIF of one pixel, which is another file for another `shade`.
    static func gif(_ name: String, shade: UInt8 = 0) -> FfiProofPicture {
        FfiProofPicture(
            name: name, mimeType: "image/gif", widthPx: 1, heightPx: 1, spoiler: false,
            bytes: .gif(shade: shade))
    }
}

extension Data {
    static func gif(shade: UInt8) -> Data {
        Data("GIF89a".utf8)
            + [1, 0, 1, 0, 0x80, 0, 0, shade, 0, 0, 255, 255, 255]
            + [0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 0x01, 0, 0x3B]
    }
}
