import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct PictureDataTests {
    /// One read gives 256 KiB at most.
    @Test(.timeLimit(.minutes(1)))
    func aPictureLargerThanOneReadArrivesWhole() async throws {
        try await withProofServer { proof, session in
            let size: UInt32 = 600 * 1024 + 7
            let source = try await proof.mediaSource(server: .primary, sizeBytes: size)
            let fetched = try await session.pictureData(source)
            #expect(fetched.count == Int(size))
            #expect(try await session.pictureData(source) == fetched)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPictureThatTheServerDoesNotHaveFails() async throws {
        try await withProofServer { _, session in
            await #expect(throws: (any Error).self) {
                try await session.pictureData(
                    .attachment(id: "00000000-0000-7000-8000-000000000000"))
            }
        }
    }
}
