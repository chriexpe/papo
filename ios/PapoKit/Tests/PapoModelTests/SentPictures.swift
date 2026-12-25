//! Messages with pictures that somebody else sent, for tests.

import Foundation
import PapoFFI

extension FfiProofPicture {
    /// One pixel, of which the server says that it is this large.
    static func test(
        _ name: String, width: UInt32 = 1200, height: UInt32 = 800, spoiler: Bool = false,
        mimeType: String = "image/png"
    ) -> FfiProofPicture {
        FfiProofPicture(
            name: name, mimeType: mimeType, widthPx: width, heightPx: height, spoiler: spoiler,
            bytes: .png)
    }
}
