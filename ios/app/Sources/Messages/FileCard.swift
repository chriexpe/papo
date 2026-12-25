//! A file that someone attached, or a sound that this iPhone does not play. Open downloads it and shows
//! it in Apple's Quick Look, from where it can be saved or shared.

import PapoFFI
import PapoModel
import SwiftUI

struct FileCard: View {
    let attachment: FfiAttachment
    let account: OpenAccount
    var identifier = "message-file"
    /// Whether it may still turn into the player of a sound.
    var hasRoomOfPlayer = false

    @Environment(AppModel.self) private var model
    @State private var opening = FileOpening()

    var body: some View {
        FileCardLayout(
            name: attachment.fileName,
            kind: attachment.hiddenUntilRevealed
                ? attachment.coverWords : attachment.kind.cardWords,
            size: attachment.sizeBytes.map { Text($0, format: .byteCount(style: .file)) },
            hasRoomOfPlayer: hasRoomOfPlayer
        ) {
            openButton
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        .onDisappear { opening.cancel() }
    }

    private var openButton: some View {
        Button {
            opening.open(.file(attachment), of: account, problems: model.outcomes)
        } label: {
            Text("Open")
                .font(.subheadline.weight(.semibold))
                // Keeps its room, so that the name beside it does not wrap another way.
                .opacity(opening.isLoading ? 0 : 1)
                .overlay {
                    if opening.isLoading { ProgressView() }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .disabled(opening.isLoading)
        .accessibilityLabel("Open \(attachment.fileName)")
        .accessibilityIdentifier("open-file")
    }
}

extension FfiAttachmentKind {
    /// Nil for an ordinary file.
    var cardWords: LocalizedStringKey? {
        switch self {
        case .video: "Video"
        case .audio: "Audio"
        case .file, .image, .gif: nil
        }
    }
}

/// A file's card, as high for one that is still being sent as for the same one on the server.
struct FileCardLayout<Control: View>: View {
    let name: String
    /// What it is. Nil for an ordinary file.
    let kind: LocalizedStringKey?
    /// Nil when nobody knows it.
    let size: Text?
    /// How much of it went up, from 0 to 1, as a line along the lower edge. Nil draws none.
    var share: Double?
    /// Whether it is as high as the player of a sound, which it may turn into.
    var hasRoomOfPlayer = false
    @ViewBuilder let button: Control

    var body: some View {
        ZStack {
            if hasRoomOfPlayer { SoundRoom(name: name) }
            HStack(spacing: 12) {
                Image(decorative: "file").foregroundStyle(Color.papoMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(.subheadline.weight(.medium))
                        .truncationMode(.middle)
                    details.font(.caption).foregroundStyle(Color.papoMuted)
                }
                // More would be higher than the player where the text is very large.
                .lineLimit(hasRoomOfPlayer ? 1 : nil)
                // Also where there is no button.
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                button
            }
            .padding(12)
        }
        .background(Color.papoTile)
        .overlay(alignment: .bottomLeading) {
            if let share {
                Rectangle()
                    .fill(.tint)
                    .frame(height: 2)
                    .scaleEffect(x: share, anchor: .leading)
                    .animation(.linear(duration: 0.1), value: share)
            }
        }
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
    }

    private var details: some View {
        HStack(spacing: 4) {
            if let kind {
                Text(kind)
                if size != nil { Text(verbatim: "·").accessibilityHidden(true) }
            }
            size
        }
    }
}
