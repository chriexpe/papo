//! What a message that was found has besides its words: its files and the cards of its links. They are
//! only shown here. Playing, opening and loading them belongs to the message in its conversation, where
//! a tap on the result leads.

import PapoFFI
import PapoModel
import SwiftUI

struct ResultContents: View {
    let message: MessageRow
    let account: OpenAccount
    /// Hears which cards show less than there is, for the menu of the result.
    let reader: CardReader

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MessageFilesView(row: message, account: account)
            ForEach(message.previews) { preview in
                LinkPreviewView(preview: preview, account: account, reader: reader)
            }
        }
        .environment(\.playsMedia, false)
        .tint(.papoLink)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    private var spoken: String {
        let files = message.attachments.map(\.spokenInResult)
        let cards = message.previews.map { preview in
            preview.card.map { $0.spokenTitle ?? $0.site.name ?? "" }
                ?? String(localized: "Image")
        }
        return (files + cards).filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension FfiAttachment {
    fileprivate var spokenInResult: String {
        switch showing {
        case .picture: kind.pictureName()
        case .video: String(localized: "Video")
        case .sound: String(localized: "Audio")
        case .file: fileName
        case .blocked: String(localized: "Media unavailable")
        }
    }
}
