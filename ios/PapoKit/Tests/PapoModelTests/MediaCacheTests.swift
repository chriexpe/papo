//! How much room the kept media take, and what clearing them leaves.

import PapoFFI
import Testing

@testable import PapoModel

/// The app keeps a little of its own meanwhile, so only what is as large as the test's file counts.
@MainActor
@Suite struct MediaCacheTests {
    @Test(.timeLimit(.minutes(1)))
    func clearingTakesWhatWasDownloaded() async throws {
        try await withProofServer { proof, session in
            let cache = MediaCache(client: try proof.client())
            let size: UInt32 = 600 * 1024
            let source = try await proof.mediaSource(server: .primary, sizeBytes: size)
            _ = try await session.pictureData(source)
            await cache.measure()
            #expect(try #require(cache.bytes) >= UInt64(size))

            await cache.clear()
            #expect(try #require(cache.bytes) < UInt64(size))
            #expect(!cache.hasFailed && !cache.isBeingCleared && !cache.isBeingMeasured)
            // It comes again from the server.
            #expect(try await session.pictureData(source).count == Int(size))
        }
    }

    /// The SDK keeps those apart from the pictures.
    @Test(.timeLimit(.minutes(1)))
    func clearingTakesAVideoThatWasPlayed() async throws {
        try await withProofServer { proof, session in
            let cache = MediaCache(client: try proof.client())
            let size: UInt32 = 600 * 1024
            // What is still being read stays until the SDK tidies up, and a reader that was closed can
            // hold its video a moment longer.
            for _ in 1...10 {
                let source = try await proof.mediaSource(server: .primary, sizeBytes: size)
                let reader = MediaReader(source, of: session)
                try await reader.read(from: 0, to: .max) { _ in }
                await reader.close()
                // It is kept once all of it is there, a moment after the last byte was read.
                try await eventually {
                    try await proof.client().diskUsage().videoBytes >= UInt64(size)
                }
                // Nothing says when the SDK has let go of it.
                try await Task.sleep(for: .milliseconds(100))
                await cache.clear()
                #expect(!cache.hasFailed)
                if try #require(cache.bytes) < UInt64(size) { return }
            }
            Issue.record("no video was cleared")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatCannotBeClearedIsNoSuccess() async throws {
        try await withProofServer { proof, _ in
            let client = try proof.client()
            let cache = MediaCache(client: client)
            await cache.measure()
            _ = try await runBlocking { try client.shutdown() }
            await cache.clear()
            #expect(cache.hasFailed && cache.bytes == nil && !cache.isBeingCleared)
        }
    }
}
