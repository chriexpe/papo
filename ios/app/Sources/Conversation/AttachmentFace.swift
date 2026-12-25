//! What a file of the message being written looks like: its picture, or an icon for what it is.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentFace: View {
    let file: DraftAttachment
    let composer: Composer
    /// The longer side in points of the largest picture that is drawn.
    let pictureSide: CGFloat

    @Environment(\.displayScale) private var scale
    @State private var look = Look.waiting

    private enum Look {
        /// Until the file is there and was looked into.
        case waiting
        case picture(UIImage)
        case icon
    }

    var body: some View {
        ZStack {
            switch look {
            case .waiting:
                ProgressView()
            case .picture(let image):
                DrawnPicture(image: image, fit: .fill)
                    .accessibilityElement()
                    .accessibilityLabel("Image")
            case .icon:
                icon.foregroundStyle(Color.papoMuted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: file.isThere) {
            guard file.isThere else { return }
            let picture = await Pictures.decode(
                composer.pictureData(of: file), maxPixels: Int(pictureSide * scale))
            look = picture.map(Look.picture) ?? .icon
        }
    }

    @ViewBuilder private var icon: some View {
        switch file.kindByName {
        case .video: Image("camera").accessibilityLabel("Video")
        case .audio: Image("speaker").accessibilityLabel("Audio")
        case .image, .gif, .file: Image(decorative: "file")
        }
    }
}

extension DraftAttachment {
    /// Whether the SDK has all of it.
    var isThere: Bool {
        if case .ready = state { true } else { false }
    }

    /// Nil until the file was fetched.
    var size: String? {
        sizeBytes.map { Int64($0).formatted(.byteCount(style: .file)) }
    }
}
