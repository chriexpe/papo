//! One file of the message being written: its picture or what it is, its name and size, and the
//! button that takes it out again.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentTile: View {
    let file: DraftAttachment
    let composer: Composer

    @Environment(\.displayScale) private var scale
    @State private var face = Face.waiting

    private enum Face {
        /// Until the file is there and was looked into.
        case waiting
        case picture(UIImage)
        case icon
    }

    private static let faceSize = CGSize(width: 104, height: 72)
    /// The longer side of an upright photo that is as wide as the tile.
    private static let pictureSide: CGFloat = 160

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            drawnFace
                .frame(width: Self.faceSize.width, height: Self.faceSize.height)
            words
        }
        .frame(width: Self.faceSize.width)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("attachment")
        .background(Color.papoTile)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .topTrailing) { removeButton }
        .task(id: isThere) {
            guard isThere else { return }
            let picture = await Pictures.decode(
                composer.pictureData(of: file), maxPixels: Int(Self.pictureSide * scale))
            face = picture.map(Face.picture) ?? .icon
        }
    }

    private var isThere: Bool {
        if case .ready = file.state { true } else { false }
    }

    @ViewBuilder private var drawnFace: some View {
        switch face {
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

    @ViewBuilder private var icon: some View {
        switch file.kindByName {
        case .video: Image("camera").accessibilityLabel("Video")
        case .audio: Image("speaker").accessibilityLabel("Audio")
        case .image, .gif, .file: Image(decorative: "file")
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: file.name).font(.caption).truncationMode(.middle)
            // Keeps its line while the size is unknown, so that the field does not grow once more.
            Text(verbatim: size ?? " ")
                .font(.caption2)
                .foregroundStyle(Color.papoMuted)
                .accessibilityHidden(size == nil)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private var size: String? {
        file.sizeBytes.map { Int64($0).formatted(.byteCount(style: .file)) }
    }

    private var removeButton: some View {
        Button {
            composer.remove(file)
        } label: {
            Image("x")
                .resizable()
                .frame(width: 18, height: 18)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                // Readable on any picture.
                .background(.black.opacity(0.65), in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(file.name)")
        .accessibilityIdentifier("remove-attachment")
    }
}
