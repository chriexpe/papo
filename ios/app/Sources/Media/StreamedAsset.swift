//! A video for Apple's players that the app feeds itself: the SDK downloads it, because only the SDK can
//! ask the server for it, and keeps it.

import AVFoundation
import PapoFFI
import PapoModel
import UniformTypeIdentifiers

/// Keep it for as long as something plays the asset, and close it then.
final class StreamedAsset: NSObject {
    let asset: AVURLAsset
    let reader: MediaReader

    /// Opened by nobody: a scheme that iOS does not know makes it ask here for every byte.
    private static let address = URL(string: "papo-video://attachment")!

    /// What the file says it is, for a player that asks.
    private let type: UTType
    /// What the player waits for at this moment.
    private var answers: [ObjectIdentifier: Task<Void, Never>] = [:]

    /// Without a `type` it is taken for the usual one.
    init(_ reader: MediaReader, type: UTType?) {
        self.reader = reader
        self.type = type ?? .mpeg4Movie
        asset = AVURLAsset(url: Self.address)
        super.init()
        asset.resourceLoader.setDelegate(self, queue: .main)
    }

    /// A video of a message that the server has.
    convenience init(_ id: String, mimeType: String?, of session: FfiSession) {
        self.init(
            MediaReader(.attachment(id: id), of: session),
            type: mimeType.flatMap { UTType(mimeType: $0, conformingTo: .movie) })
    }

    /// Until then its download holds up everything else that wants the same file.
    func close() {
        for answer in answers.values { answer.cancel() }
        answers = [:]
        Task { [reader] in await reader.close() }
    }

    private func answer(_ request: AVAssetResourceLoadingRequest) async {
        do {
            if let facts = request.contentInformationRequest {
                facts.contentLength = Int64(clamping: try await reader.lengthBytes())
                facts.contentType = type.identifier
                facts.isByteRangeAccessSupported = true
            }
            if let part = request.dataRequest {
                let end =
                    part.requestsAllDataToEndOfResource
                    ? .max : UInt64(part.requestedOffset) + UInt64(part.requestedLength)
                try await reader.read(from: UInt64(part.currentOffset), to: end) { bytes in
                    part.respond(with: bytes)
                }
            }
            request.finishLoading()
        } catch {
            if !request.isCancelled { request.finishLoading(with: error) }
        }
    }
}

// It asks on the main queue, as it was told to.
extension StreamedAsset: @preconcurrency AVAssetResourceLoaderDelegate {
    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
    ) -> Bool {
        let id = ObjectIdentifier(request)
        answers[id] = Task {
            await answer(request)
            answers[id] = nil
        }
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader, didCancel request: AVAssetResourceLoadingRequest
    ) {
        answers.removeValue(forKey: ObjectIdentifier(request))?.cancel()
    }
}
