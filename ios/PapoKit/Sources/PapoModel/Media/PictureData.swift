//! The encoded bytes of a picture from the SDK, which caches them and decides who may see them.
//! Decoding is the app's.

public import Foundation
public import PapoFFI

/// The most that one read may ask for.
private let chunkBytes: UInt64 = 256 * 1024

extension FfiSession {
    /// A picture's bytes: those kept on this device, else from the server.
    public func pictureData(_ source: FfiMediaSource) async throws -> Data {
        let media: FfiMediaBytes
        do {
            media = try await mediaCached(source: source)
        } catch {
            try Task.checkCancellation()
            media = try await mediaFetch(source: source)
        }
        // Copying a large picture takes a while, and holds up its thread.
        return try await runBlocking {
            defer { media.release() }
            return try wholeData(lengthBytes: try media.info().lengthBytes) { offset, count in
                try media.read(offsetBytes: offset, lengthBytes: count)
            }
        }
    }
}

/// Puts together what the SDK gives piece by piece. `read` takes an offset and a length in bytes.
func wholeData(
    lengthBytes: UInt64, read: (UInt64, UInt32) throws -> Data
) rethrows -> Data {
    var data = Data(capacity: Int(lengthBytes))
    try forEachPiece(lengthBytes: lengthBytes) { data.append(try read($0, $1)) }
    return data
}

/// Goes through a file in the pieces in which the SDK gives it. `body` takes an offset and a length in
/// bytes.
func forEachPiece(
    lengthBytes: UInt64, _ body: (UInt64, UInt32) throws -> Void
) rethrows {
    for offset in stride(from: 0, to: lengthBytes, by: Int(chunkBytes)) {
        try body(offset, UInt32(min(chunkBytes, lengthBytes - offset)))
    }
}
