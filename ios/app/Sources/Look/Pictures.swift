//! Pictures decoded for the screen. The SDK keeps their bytes and decides who may see them; this
//! keeps the ones just drawn, so that a row scrolled back shows its picture at once.

import ImageIO
import PapoFFI
import PapoModel
import SwiftUI

final class Pictures {
    /// One picture as one account sees it, no larger than it is drawn.
    nonisolated struct Request: Hashable {
        let account: FfiAccountId
        let source: FfiMediaSource
        /// Of the account's `pictureChanges`, so that a changed picture is another request.
        let revision: Int
        /// The longer side's, in pixels.
        let maxPixels: Int
    }

    private nonisolated final class Key: NSObject {
        let request: Request

        init(_ request: Request) { self.request = request }

        override var hash: Int { request.hashValue }

        override func isEqual(_ other: Any?) -> Bool {
            (other as? Key)?.request == request
        }
    }

    /// Of the longer side of a picture that is cut by hand. The frame shows a quarter of it at the
    /// least, about one pixel for each of the screen's.
    nonisolated static let mostPixels = 4096

    private let decoded = NSCache<Key, UIImage>()
    private var loading: [Request: Task<UIImage?, Never>] = [:]

    init() {
        decoded.totalCostLimit = 64 * 1024 * 1024
    }

    /// The picture if it was drawn lately.
    func decoded(_ request: Request) -> UIImage? {
        decoded.object(forKey: Key(request))
    }

    /// Nil when it cannot be had now or is no picture. Rows that ask for the same one share the
    /// work, which goes on when a row scrolls away.
    func picture(_ request: Request, from session: FfiSession) async -> UIImage? {
        if let picture = decoded(request) { return picture }
        if let task = loading[request] { return await task.value }
        let task = Task {
            let data = try? await session.pictureData(request.source)
            return await Self.decode(data, maxPixels: request.maxPixels)
        }
        loading[request] = task
        let picture = await task.value
        loading[request] = nil
        if let picture { keep(picture, for: request) }
        return picture
    }

    func keep(_ picture: UIImage, for request: Request) {
        let bytes = picture.size.width * picture.size.height * 4
        decoded.setObject(picture, forKey: Key(request), cost: Int(bytes))
    }

    /// Straight to the size it is drawn at: a photo decoded whole can take 200 MB.
    @concurrent
    nonisolated static func decode(_ data: Data?, maxPixels: Int) async -> UIImage? {
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            .map { UIImage(cgImage: $0) }
    }
}
