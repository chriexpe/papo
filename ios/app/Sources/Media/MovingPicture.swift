//! The images of a GIF, one after another and each for as long as the file says.

import ImageIO
import UIKit

extension Pictures {
    /// They come until whoever takes them stops, or as often as the file says; then the last one stays.
    /// None comes from what is no GIF.
    static func images(of gif: Data) -> AsyncStream<UIImage> {
        // Only the newest one: who is late goes on with what belongs there now.
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { images in
            let status = CGAnimateImageDataWithBlock(gif as CFData, nil) { _, image, stop in
                if case .terminated = images.yield(UIImage(cgImage: image)) {
                    stop.pointee = true
                }
            }
            if status != noErr { images.finish() }
        }
    }
}
