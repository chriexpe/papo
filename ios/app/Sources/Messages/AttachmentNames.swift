//! What a file is called on the screen, and what VoiceOver calls a picture.

import Foundation
import PapoFFI
import PapoModel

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

extension MessageMedia {
    /// What VoiceOver calls the picture at this place among those of its message or page.
    func name(at index: Int = 0, of count: Int = 1) -> String {
        let name = kind.pictureName(at: index, of: count)
        guard case .page(let picture) = self, let words = picture.altText else { return name }
        return "\(name): \(words)"
    }

    /// What is written under it in the viewer: a file's name, or what a page says about its picture.
    var caption: String? {
        switch self {
        case .file(let attachment): attachment.fileName
        case .page(let picture): picture.altText
        }
    }
}
