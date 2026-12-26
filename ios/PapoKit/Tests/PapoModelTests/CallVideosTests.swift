//! What people show in a call, against the loopback server.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CallVideosTests {
    @Test(.timeLimit(.minutes(1)))
    func aScreenStandsOutAndThenTheCameraOfWhoTalks() async throws {
        try await withCall { call, _, place, proof in
            try await proof.seat(2, showsCamera: true)
            try await proof.seat(3, showsCamera: true, sharesScreen: true)
            await call.join(place, with: .speaking)
            try await eventually { call.videos.tiles.count == 3 }
            #expect(call.videos.featured?.kind == .screen)

            try await proof.seat(3, showsCamera: true)
            try await eventually { call.videos.tiles.count == 2 }
            #expect(call.videos.featured?.kind == .camera)

            call.leave()
            try await eventually { call.videos.tiles.isEmpty }
            #expect(call.videos.featured == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPinnedOneStaysUntilItIsGone() async throws {
        try await withCall { call, _, place, proof in
            try await proof.seat(2, showsCamera: true)
            try await proof.seat(3, sharesScreen: true)
            await call.join(place, with: .speaking)
            try await eventually { call.videos.tiles.count == 2 }
            let camera = try #require(call.videos.tiles.first { $0.kind == .camera })
            call.videos.pin(camera)
            #expect(call.videos.featured == camera)
            try await proof.seat(2)
            try await eventually { call.videos.pinned == nil }
            #expect(call.videos.featured?.kind == .screen)
        }
    }
}
