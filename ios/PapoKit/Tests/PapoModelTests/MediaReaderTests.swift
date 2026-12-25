import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// What the server's long file holds: byte n is n mod 251.
private func expected(_ range: Range<Int>) -> Data {
    Data(range.map { UInt8($0 % 251) })
}

/// Collects what a read gives, in the order in which it comes.
private final class Taken: @unchecked Sendable {
    private let lock = NSLock()
    private var pieces: [Data] = []

    func take(_ piece: Data) {
        lock.withLock { pieces.append(piece) }
    }

    var bytes: Data { lock.withLock { pieces.reduce(Data(), +) } }
    var count: Int { lock.withLock { pieces.count } }
}

extension MediaReader {
    fileprivate func bytes(from start: UInt64, to end: UInt64 = .max) async throws -> Data {
        let taken = Taken()
        try await read(from: start, to: end) { taken.take($0) }
        return taken.bytes
    }
}

/// A file of 300 KB whose connection breaks when it is told to.
private actor BreakingFile {
    private(set) var timesOpened = 0
    private var readsUntilBroken: [Int]
    private let failure: FfiMediaError

    /// How many reads each opened stream answers before it fails for good.
    init(answering readsUntilBroken: [Int], then failure: FfiMediaError) {
        self.readsUntilBroken = readsUntilBroken
        self.failure = failure
    }

    func open() -> any MediaBytes {
        timesOpened += 1
        let reads = readsUntilBroken.isEmpty ? Int.max : readsUntilBroken.removeFirst()
        return Stream(readsLeft: reads, failure: failure)
    }

    private final class Stream: MediaBytes, @unchecked Sendable {
        // One read at a time, which is what the reader promises.
        private var readsLeft: Int
        private let failure: FfiMediaError

        init(readsLeft: Int, failure: FfiMediaError) {
            self.readsLeft = readsLeft
            self.failure = failure
        }

        func totalBytes() -> UInt64? { 300_000 }

        func read(offsetBytes: UInt64, lengthBytes: UInt32) throws -> Data {
            guard readsLeft > 0 else { throw failure }
            readsLeft -= 1
            let start = min(Int(offsetBytes), 300_000)
            return expected(start..<min(start + Int(lengthBytes), 300_000))
        }

        func release() {}
    }
}

@MainActor
@Suite struct MediaReaderTests {
    @Test(.timeLimit(.minutes(1)))
    func aFileComesWholeAndInOrder() async throws {
        try await withProofServer { proof, session in
            let source = try await proof.mediaSource(server: .primary, sizeBytes: 1_000_000)
            let reader = MediaReader(source, of: session)

            #expect(try await reader.lengthBytes() == 1_000_000)
            #expect(try await reader.bytes(from: 0) == expected(0..<1_000_000))
            await reader.close()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPartIsGivenToTheByte() async throws {
        try await withProofServer { proof, session in
            let source = try await proof.mediaSource(server: .primary, sizeBytes: 1_000_000)
            let reader = MediaReader(source, of: session)

            #expect(try await reader.bytes(from: 777, to: 779) == expected(777..<779))
            #expect(try await reader.bytes(from: 999_990) == expected(999_990..<1_000_000))
            #expect(try await reader.bytes(from: 1_000_000).isEmpty)
            #expect(try await reader.bytes(from: 5_000_000, to: 5_000_001).isEmpty)
            await reader.close()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func severalPlacesCanBeReadAtOnce() async throws {
        try await withProofServer { proof, session in
            let source = try await proof.mediaSource(server: .primary, sizeBytes: 12_000_000)
            let reader = MediaReader(source, of: session)

            async let start = reader.bytes(from: 0, to: 300_000)
            async let end = reader.bytes(from: 11_800_000)
            async let middle = reader.bytes(from: 5_000_000, to: 5_100_000)

            #expect(try await start == expected(0..<300_000))
            #expect(try await end == expected(11_800_000..<12_000_000))
            #expect(try await middle == expected(5_000_000..<5_100_000))
            await reader.close()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aVideoOfAMessageCanBeRead() async throws {
        try await withProofServer { proof, session in
            let channel = proof.channelIds(server: .primary)[0]
            try await session.withTimeline(channelId: channel) { timeline in
                let state = TimelineState()
                let following = Task { try await state.follow(timeline, of: session) }
                try await eventually { !state.messageIds.isEmpty }
                let id = try await proof.publishVideo(server: .primary, channel: 0)
                @MainActor func row() -> MessageRow? {
                    state.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
                }
                try await eventually { row() != nil }
                let video = try #require(row()?.attachments.first)

                #expect(video.kind == .video)
                #expect(video.mediaSize == .exact(widthPx: 320, heightPx: 180))
                #expect(video.thumbnailId == nil)

                let source = FfiMediaSource.attachment(id: try #require(video.id))
                let reader = MediaReader(source, of: session)
                #expect(try await Int64(reader.lengthBytes()) == video.sizeBytes)
                let bytes = try await reader.bytes(from: 0)
                // What a sender's own row goes by must be what the server says.
                let size = try videoSize(lengthBytes: UInt64(bytes.count)) { offset, count in
                    bytes.dropFirst(Int(offset)).prefix(Int(count))
                }
                #expect(size == video.mediaSize)
                await reader.close()
                following.cancel()
                try await following.value
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileThatIsGoneWillNotWorkLaterEither() async throws {
        try await withProofServer { _, session in
            let nowhere = FfiMediaSource.attachment(id: "00000000-0000-4000-8000-000000000009")
            let reader = MediaReader(nowhere, of: session)

            await #expect(throws: FfiMediaError.self) { try await reader.lengthBytes() }
            #expect(await !reader.mayWorkLater)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileGoesOnAfterTheConnectionWasLostAndCameBack() async throws {
        try await withProofServer { proof, session in
            let source = try await proof.mediaSource(server: .primary, sizeBytes: 30_000_000)
            let reader = MediaReader(source, of: session)
            #expect(try await reader.bytes(from: 0, to: 1_000) == expected(0..<1_000))

            let before = session.generation()
            try await proof.disconnectGateway(server: .primary)
            try await eventually { session.generation() != before }
            try await session.online()

            #expect(try await reader.bytes(from: 29_999_000) == expected(29_999_000..<30_000_000))
            await reader.close()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBrokenDownloadGoesOnWhereItStopped() async throws {
        let file = BreakingFile(answering: [2, 1], then: .Unavailable)
        let reader = MediaReader { await file.open() }

        #expect(try await reader.bytes(from: 0) == expected(0..<300_000))
        #expect(await file.timesOpened == 3)
    }

    @Test(.timeLimit(.minutes(1)))
    func aDownloadThatBreaksAtOnceTwiceIsAFailure() async throws {
        let file = BreakingFile(answering: [1, 0], then: .Unavailable)
        let reader = MediaReader { await file.open() }

        await #expect(throws: FfiMediaError.Unavailable) { try await reader.bytes(from: 0) }
        #expect(await file.timesOpened == 2)
        #expect(await reader.mayWorkLater)
        // A player asks for other places too, but fails for the one that it missed.
        #expect(try await reader.bytes(from: 0, to: 10) == expected(0..<10))
        #expect(await reader.mayWorkLater)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileThatIsTooLargeIsNotOpenedAgain() async throws {
        let file = BreakingFile(answering: [0], then: .TooLarge)
        let reader = MediaReader { await file.open() }

        await #expect(throws: FfiMediaError.TooLarge) { try await reader.bytes(from: 0) }
        #expect(await file.timesOpened == 1)
        #expect(await !reader.mayWorkLater)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileOfUnknownLengthWillNotWorkLaterEither() async throws {
        let reader = MediaReader { WaitingFile(totalBytes: nil) }

        await #expect(throws: (any Error).self) { try await reader.lengthBytes() }
        #expect(await !reader.mayWorkLater)
    }

    @Test(.timeLimit(.minutes(1)))
    func closingEndsAReadThatWaits() async throws {
        let file = WaitingFile(totalBytes: 1_000)
        let reader = MediaReader { file }
        let first = Task { try await reader.bytes(from: 0) }
        let second = Task { try await reader.bytes(from: 100) }
        try await eventually { file.isWaiting }

        await reader.close()

        await #expect(throws: CancellationError.self) { try await first.value }
        await #expect(throws: CancellationError.self) { try await second.value }
        await #expect(throws: CancellationError.self) { try await reader.lengthBytes() }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCancelledReadGivesNothingMoreAndLetsTheNextOneIn() async throws {
        let file = BreakingFile(answering: [], then: .Unavailable)
        let reader = MediaReader { await file.open() }
        let taken = Taken()
        let seeking = Task {
            try await reader.read(from: 0) { piece in
                taken.take(piece)
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }

        await #expect(throws: CancellationError.self) { try await seeking.value }
        #expect(taken.count == 1)
        #expect(try await reader.bytes(from: 200_000, to: 200_010) == expected(200_000..<200_010))
    }
}

/// Never answers, until it is released.
private final class WaitingFile: MediaBytes, @unchecked Sendable {
    private let length: UInt64?
    private let lock = NSLock()
    private var waiting: CheckedContinuation<Data, any Error>?

    init(totalBytes: UInt64?) {
        length = totalBytes
    }

    var isWaiting: Bool { lock.withLock { waiting != nil } }

    func totalBytes() -> UInt64? { length }

    func read(offsetBytes: UInt64, lengthBytes: UInt32) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock { waiting = continuation }
        }
    }

    func release() {
        let waiting = lock.withLock {
            defer { self.waiting = nil }
            return self.waiting
        }
        waiting?.resume(throwing: FfiMediaError.Boundary(reason: .Closed))
    }
}
