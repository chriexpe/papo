//! One attachment of a message: a picture, a video, a sound, a file, or none of them when the server
//! blocked it.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentView: View {
    let attachment: FfiAttachment
    let account: OpenAccount

    var body: some View {
        switch attachment.showing {
        case .picture:
            MessagePicture(pictures: [.file(attachment)], account: account)
        case .video:
            VideoAttachment(attachment: attachment, account: account)
        case .sound:
            SoundAttachment(attachment: attachment, account: account)
        case .file:
            FileCard(attachment: attachment, account: account)
        case .blocked:
            blocked
        }
    }

    private var blocked: some View {
        HStack(spacing: 12) {
            Image(decorative: "shield")
            Text("Media unavailable").font(.subheadline)
        }
        .foregroundStyle(Color.papoMuted)
        .padding(12)
        .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
    }
}

extension FfiAttachment {
    /// Why it is covered until the person asks for it.
    var coverWords: LocalizedStringKey {
        moderation == .sensitive ? "Sensitive media" : "Spoiler"
    }
}
