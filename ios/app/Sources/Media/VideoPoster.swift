//! The first picture of a video, for its row. The server has none, so it is drawn from the video, for
//! which its beginning and its index are downloaded.

import AVFoundation
import PapoFFI
import UIKit

extension Pictures {
    /// Nil when it cannot be had now. Ends as soon as its task is cancelled, since the download holds up
    /// the player.
    func poster(_ request: Request, mimeType: String?, from session: FfiSession) async -> UIImage? {
        if let poster = decoded(request) { return poster }
        // A row that flies past is not worth a download.
        try? await Task.sleep(for: .milliseconds(200))
        if Task.isCancelled { return nil }
        let video = StreamedAsset(request.source, mimeType: mimeType, of: session)
        defer { video.close() }
        let generator = AVAssetImageGenerator(asset: video.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: request.maxPixels, height: request.maxPixels)
        let first = await withTaskCancellationHandler {
            try? await generator.image(at: .zero).image
        } onCancel: {
            Task { await video.reader.close() }
        }
        guard let first, !Task.isCancelled else { return nil }
        let poster = UIImage(cgImage: first)
        keep(poster, for: request)
        return poster
    }
}
