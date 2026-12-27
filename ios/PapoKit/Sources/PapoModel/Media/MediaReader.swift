//! The bytes of one video, from wherever a player wants to go on. The SDK downloads them as they are
//! read and decides what it keeps; it allows one read at a time, while a player asks for several
//! places at once. So everybody takes turns here, a piece each. Playing is the app's.

public import Foundation
public import PapoFFI

/// Close it when nobody watches any more: as long as it is open, it holds a download that another
/// reader of the same file waits for. Saving the file waits for nobody.
public actor MediaReader {
    /// On a slow connection the next one in turn waits for this much at most.
    static let mostBytes: UInt32 = 64 * 1024

    /// Whether a read failed for a reason that may pass, as a lost connection does. A player that
    /// fails without that never plays the file: the server refuses it for good, or its bytes came
    /// and are of no kind that the player knows. Later reads do not change it, because a player asks
    /// for several places at once and fails for the one that it missed.
    public private(set) var mayWorkLater = false

    private let open: @Sendable () async throws -> any MediaBytes
    private var file: (any MediaBytes)?
    private var isClosed = false
    /// Ends when the last turn that was given out is over.
    private var lastTurn: Task<Void, Never>?

    /// A file that the server has.
    public init(_ source: FfiMediaSource, of session: FfiSession) {
        self.init { try await session.mediaStream(source: source) }
    }

    /// A file that the SDK holds for sending.
    init(_ file: FfiStagedAttachment, of session: FfiSession) {
        self.init {
            StagedBytes(
                file: try await session.openStaged(source: file),
                lengthBytes: try file.sizeBytes())
        }
    }

    init(open: @escaping @Sendable () async throws -> any MediaBytes) {
        self.open = open
    }

    /// How long the whole file is. No player can do without it, so this throws when the server does
    /// not say.
    public func lengthBytes() async throws -> UInt64 {
        try await inTurn { file in
            guard let length = try file.totalBytes() else { throw UnknownLength() }
            return length
        }
    }

    /// Gives the bytes from `start` up to `end` or the end of the file, in order and in pieces.
    /// Cancelling the task ends it before the next piece.
    public func read(
        from start: UInt64, to end: UInt64 = .max, _ take: @Sendable (Data) -> Void
    ) async throws {
        var next = start
        while next < end {
            let offset = next
            let count = UInt32(min(end - offset, UInt64(Self.mostBytes)))
            let piece = try await inTurn { file in
                try await file.read(offsetBytes: offset, lengthBytes: count)
            }
            try Task.checkCancellation()
            guard !piece.isEmpty else { return }
            take(piece)
            next += UInt64(piece.count)
        }
    }

    /// Also ends what is being read, as if it had been cancelled.
    public func close() {
        isClosed = true
        file?.release()
        file = nil
    }

    // MARK: - Turns

    /// Runs `work` once everybody who came before had their turn.
    private func inTurn<Value: Sendable>(
        _ work: @escaping @Sendable (any MediaBytes) async throws -> Value
    ) async throws -> Value {
        let before = lastTurn
        let turn = Task {
            await before?.value
            try Task.checkCancellation()
            return try await perform(work)
        }
        lastTurn = Task { _ = await turn.result }
        return try await withTaskCancellationHandler {
            try await turn.value
        } onCancel: {
            turn.cancel()
        }
    }

    private func perform<Value: Sendable>(
        _ work: @Sendable (any MediaBytes) async throws -> Value
    ) async throws -> Value {
        let wasOpen = file != nil
        do {
            return try await work(opened())
        } catch {
            if isClosed { throw CancellationError() }
            let mayPass =
                !(error is UnknownLength) && (error as? FfiMediaError)?.isPermanent() != true
            file?.release()
            file = nil
            // The SDK gives up a download whose connection broke, as it does while a video stands
            // still for long or the app is away. A new one goes on at the same place.
            guard wasOpen, mayPass else {
                mayWorkLater = mayPass
                throw error
            }
        }
        return try await perform(work)
    }

    private func opened() async throws -> any MediaBytes {
        if isClosed { throw CancellationError() }
        if let file { return file }
        let new = try await open()
        guard !isClosed else {
            new.release()
            throw CancellationError()
        }
        file = new
        return new
    }
}

/// The server never says how long this file is.
private struct UnknownLength: Error {}

/// What `MediaReader` reads: the SDK's stream, or a stand-in for it.
protocol MediaBytes: Sendable {
    /// Nil when nobody knows.
    func totalBytes() throws -> UInt64?

    /// Fewer bytes than asked for come only at the end of the file. One read at a time.
    func read(offsetBytes: UInt64, lengthBytes: UInt32) async throws -> Data

    /// Ends a read that is waiting.
    func release()
}

extension FfiMediaStream: MediaBytes {}

/// A file that the SDK holds for sending.
struct StagedBytes: MediaBytes {
    let file: FfiStagedReader
    let lengthBytes: UInt64

    func totalBytes() -> UInt64? { lengthBytes }

    func read(offsetBytes: UInt64, lengthBytes: UInt32) async throws -> Data {
        try await runBlocking {
            try file.read(offsetBytes: offsetBytes, lengthBytes: lengthBytes)
        }
    }

    func release() { file.release() }
}
