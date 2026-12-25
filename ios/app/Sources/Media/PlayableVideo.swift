//! One video as one account sees it: a file of a message, or the video of a page whose card shows.

import AVFoundation
import PapoFFI
import PapoModel
import UniformTypeIdentifiers

struct PlayableVideo: Hashable {
    let account: FfiAccountId
    let source: FfiMediaSource
    /// What the file says it is, for a player that asks.
    let type: UTType

    init(
        _ source: FfiMediaSource, mimeType: String?, fileName: String = "", of account: OpenAccount
    ) {
        self.account = account.id
        self.source = source
        type = .video(mimeType: mimeType, fileName: fileName)
    }

    /// Nil for one that the server gives to nobody.
    init?(_ attachment: FfiAttachment, of account: OpenAccount) {
        guard let id = attachment.id else { return nil }
        self.init(
            .attachment(id: id), mimeType: attachment.mimeType,
            fileName: attachment.originalFileName ?? "", of: account)
    }

    /// False for a kind of video that iOS knows it cannot play. A file that the server found no kind
    /// for is tried.
    static func mayPlay(_ mimeType: String?) -> Bool {
        guard let mimeType, mimeType.hasPrefix("video/") else { return true }
        return AVURLAsset.isPlayableExtendedMIMEType(mimeType)
    }
}
