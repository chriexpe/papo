//! What a file is called on the screen, and what VoiceOver calls a picture.

import Foundation
import PapoFFI

extension FfiAttachment {
    var fileName: String { originalFileName ?? String(localized: "Unnamed") }
}

extension FfiAttachmentKind {
    /// What VoiceOver calls the picture at this place among those of its message.
    func pictureName(at index: Int = 0, of count: Int = 1) -> String {
        if count == 1 {
            return self == .gif ? String(localized: "GIF") : String(localized: "Image")
        }
        return self == .gif
            ? String(localized: "GIF \(index + 1) of \(count)")
            : String(localized: "Image \(index + 1) of \(count)")
    }
}
