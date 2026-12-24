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
            let length = try media.info().lengthBytes
            var data = Data(capacity: Int(length))
            for offset in stride(from: 0, to: length, by: Int(chunkBytes)) {
                let rest = min(chunkBytes, length - offset)
                data.append(try media.read(offsetBytes: offset, lengthBytes: UInt32(rest)))
            }
            return data
        }
    }
}
