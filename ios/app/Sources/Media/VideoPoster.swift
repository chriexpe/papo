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
        _ request: Request, of video: FfiAttachment, from session: FfiSession
    ) async -> UIImage? {
        if let poster = decoded(request) { return poster }
        // A row that flies past is not worth a download.
        try? await Task.sleep(for: .milliseconds(200))
        guard let id = video.id, !Task.isCancelled else { return nil }
        let stream = StreamedAsset(id, mimeType: video.mimeType, of: session)
        let poster = await stream.firstPicture(maxPixels: request.maxPixels)
        if let poster { keep(poster, for: request) }
        return poster
    }
}

extension StreamedAsset {
    /// Closes the asset, however this ends.
    func firstPicture(maxPixels: Int) async -> UIImage? {
        defer { close() }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        let picture = await withTaskCancellationHandler {
            try? await generator.image(at: .zero).image
        } onCancel: {
            Task { await reader.close() }
        }
        guard let picture, !Task.isCancelled else { return nil }
        return UIImage(cgImage: picture)
    }
}
