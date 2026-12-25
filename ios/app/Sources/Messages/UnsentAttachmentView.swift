//! A file of a message that the server does not have yet, drawn from this device and as large as it
//! will be. While the message goes, it shows how far the file is and stops the whole message, which
//! is sent whole or not at all.

import PapoFFI
import PapoModel
import SwiftUI

struct UnsentAttachmentView: View {
    let file: UnsentAttachment
    /// Its place in the message.
    let index: Int
    let message: MessageRow
    let account: OpenAccount

    var body: some View {
        let progress = account.outbox[file: index, of: message.id]
        if file.isPicture {
            PictureRoom(size: file.size) { box in
                UnsentPicture(index: index, localId: message.id, box: box, account: account)
                    .overlay {
                        if isUnderway {
                            Color.black.opacity(0.4)
                            UploadRing(name: file.name, progress: progress, stop: stop)
                        }
                    }
            }
        } else {
            FileCardLayout(
                name: file.name, kind: file.kind.cardWords, size: size(progress),
                share: isUnderway ? progress?.fraction : nil
            ) {
                if isUnderway {
                    StopUploadButton(name: file.name, progress: progress, stop: stop) {
                        Image("x").frame(width: 44, height: 44).contentShape(.rect)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("unsent-file")
        }
    }

    private var isUnderway: Bool { message.sendState.map { !$0.needsDecision } ?? false }

    private func size(_ progress: FfiAttachmentProgress?) -> Text? {
        guard isUnderway, let progress else { return file.sizeBytes.map { Text($0.fileSize) } }
        return Text("\(progress.bytesUploaded.fileSize) of \(progress.totalBytes.fileSize)")
            .monospacedDigit()
    }

    private func stop() {
        Task {
            // Refused only when the message went meanwhile, or failed, which its row shows.
            try? await account.session.cancelUpload(localId: message.id)
        }
    }
}

extension UInt64 {
    fileprivate var fileSize: String { Int64(clamping: self).formatted(.byteCount(style: .file)) }
}

/// The picture from this device. The server's copy takes the same room when it comes.
private struct UnsentPicture: View {
    let index: Int
    let localId: String
    let box: PictureBox
    let account: OpenAccount

    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                DrawnPicture(image: image, fit: box.fit)
                    .accessibilityElement()
                    .accessibilityLabel("Image")
                    .accessibilityIdentifier("unsent-picture")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: localId) {
            let side = max(box.size.width, box.size.height)
            image = await Pictures.decode(
                account.session.unsentPictureData(index, of: localId),
                maxPixels: Int(side * scale))
        }
    }
}
