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
        if file.isPicture || file.isVideo {
            PictureRoom(size: file.size) { box in
                ZStack {
                    if file.isSpoiler {
                        UnsentCover()
                    } else if file.isVideo {
                        UnsentVideo(
                            file: file, index: index, localId: message.id, box: box,
                            account: account)
                    } else {
                        UnsentPicture(
                            file: file, name: file.kind.pictureName(), index: index,
                            localId: message.id, box: box, account: account)
                    }
                }
                .overlay {
                    UploadShade(
                        name: file.name, progress: progress, message: message, account: account)
                }
            }
        } else {
            FileCardLayout(
                name: file.name, kind: file.isSpoiler ? "Spoiler" : file.kind.cardWords,
                size: size(progress),
                share: message.isUnderway ? progress?.fraction : nil,
                hasRoomOfPlayer: file.hasRoomOfPlayer
            ) {
                if message.isUnderway {
                    StopUploadButton(
                        name: file.name, progress: progress, message: message, account: account
                    ) {
                        Image("x").frame(width: 44, height: 44).contentShape(.rect)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("unsent-file")
        }
    }

    private func size(_ progress: FfiAttachmentProgress?) -> Text? {
        guard message.isUnderway, let progress else {
            return file.sizeBytes.map { Text($0.fileSize) }
        }
        return Text("\(progress.bytesUploaded.fileSize) of \(progress.totalBytes.fileSize)")
            .monospacedDigit()
    }
}

extension MessageRow {
    /// Whether it goes by itself, without the person deciding anything.
    var isUnderway: Bool { sendState.map { !$0.needsDecision } ?? false }
}

extension UInt64 {
    fileprivate var fileSize: String { Int64(clamping: self).formatted(.byteCount(style: .file)) }
}

/// In the room of a picture that comes back covered. The middle belongs to the ring of the upload.
struct UnsentCover: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(decorative: "eye-off").resizable().frame(width: 16, height: 16)
            Text("Spoiler").font(.caption)
        }
        .foregroundStyle(Color.papoMuted)
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("unsent-spoiler")
    }
}

/// The picture from this device. The server's copy takes the same room when it comes.
struct UnsentPicture: View {
    let file: UnsentAttachment
    /// What VoiceOver calls it.
    let name: String
    /// Its place in the message.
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
                    .accessibilityLabel(name)
                    .accessibilityIdentifier("unsent-picture")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: localId) {
            image = await Pictures.decode(
                account.session.unsentPictureData(index, of: localId),
                maxPixels: box.longerSide(of: file.size, scale: scale))
        }
    }
}

/// The first picture of a video from this device, or an empty room where iOS cannot draw one.
private struct UnsentVideo: View {
    let file: UnsentAttachment
    /// Its place in the message.
    let index: Int
    let localId: String
    let box: PictureBox
    let account: OpenAccount

    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { VideoPicture(image: image) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Video")
        .accessibilityIdentifier("unsent-video")
        .task(id: localId) {
            guard let video = await account.session.unsentVideo(index, of: localId) else { return }
            image = await StreamedAsset(video, type: .video(fileName: file.name))
                .firstPicture(maxPixels: box.longerSide(of: file.size, scale: scale))
        }
    }
}
