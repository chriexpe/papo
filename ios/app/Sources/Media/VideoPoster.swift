//! The first picture of a video, for its row. The server has none, so it is drawn from the video, for
//! which its beginning and its index are downloaded.

import AVFoundation
import PapoFFI
import PapoModel
import UIKit

extension Pictures {
    /// The one of `video`, which is what `request` stands for. Nil when it cannot be had now. Ends as
    /// soon as its task is cancelled, since the download holds up the player.
    func poster(
        _ request: Request, of video: PlayableVideo, from session: FfiSession
    ) async -> UIImage? {
        if let poster = decoded(request) { return poster }
        // A row that flies past is not worth a download.
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return nil }
        let stream = StreamedAsset(video, from: session)
        let poster = await stream.firstPicture(maxPixels: request.maxPixels)
        if let poster { keep(poster, for: request) }
        return poster
    }
}

extension StreamedAsset {
    /// The one that is seen at `start`. Closes the asset, however this ends.
    func firstPicture(at start: CMTime = .zero, maxPixels: Int) async -> UIImage? {
        defer { close() }
        let picture = await withTaskCancellationHandler {
            try? await Self.picture(of: asset, at: start, maxPixels: maxPixels)
        } onCancel: {
            Task { await reader.close() }
        }
        return Task.isCancelled ? nil : picture
    }

    /// This many from the beginning to the end, one after another, and fewer when one cannot be drawn.
    /// Closes the asset, however this ends.
    func pictures(_ count: Int, lengthSeconds: Double, maxPixels: Int) -> AsyncStream<UIImage> {
        AsyncStream { pictures in
            let drawing = Task {
                for index in 0..<count {
                    // The middle of the part of the film that it stands for.
                    let time = CMTime(
                        seconds: lengthSeconds * (Double(index) + 0.5) / Double(count),
                        preferredTimescale: 1000)
                    guard !Task.isCancelled,
                        let picture = try? await Self.picture(
                            of: asset, at: time, maxPixels: maxPixels)
                    else { break }
                    pictures.yield(picture)
                }
                close()
                pictures.finish()
            }
            pictures.onTermination = { _ in drawing.cancel() }
        }
    }

    /// Away from the main actor, because a generator must stay with whoever made it.
    @concurrent
    private nonisolated static func picture(
        of asset: AVURLAsset, at time: CMTime, maxPixels: Int
    ) async throws -> UIImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        return UIImage(cgImage: try await generator.image(at: time).image)
    }
}
