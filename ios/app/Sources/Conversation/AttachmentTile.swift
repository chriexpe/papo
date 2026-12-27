//! One file of the message being written: its picture or what it is, its name and size, and the
//! button that takes it out again. A tap opens its options, whose marks stand beside the size.

import PapoModel
import SwiftUI

struct AttachmentTile: View {
    let file: DraftAttachment
    let composer: Composer
    let openOptions: () -> Void

    /// Grows with the text, since the name and the size have one line each.
    @ScaledMetric(relativeTo: .caption) private var textWidth = drawnWidth

    /// Up to the usual text size. A tile gets no more than twice as wide.
    private static let drawnWidth: CGFloat = 104

    private var width: CGFloat { min(max(textWidth, Self.drawnWidth), 2 * Self.drawnWidth) }

    var body: some View {
        Button(action: openOptions) {
            VStack(alignment: .leading, spacing: 0) {
                face
                    .frame(width: width, height: 72)
                words
            }
            .frame(width: width)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The SDK looks into a file only once it has all of it.
        .disabled(!file.isThere || file.isUndecided)
        .accessibilityHint("Opens the attachment’s options")
        .accessibilityIdentifier("attachment")
        .background(Color.papoTile)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .topTrailing) { removeButton }
    }

    @ViewBuilder private var face: some View {
        if file.options.isSpoiler {
            // The size line says it.
            Image(decorative: "eye-off").foregroundStyle(Color.papoMuted)
        } else {
            // An upright photo that is as wide as the tile.
            AttachmentFace(file: file, composer: composer, pictureSide: width * 1.5)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: file.name).font(.caption).truncationMode(.middle)
            HStack(spacing: 4) {
                // Keeps its line while the size is unknown, so that the field does not grow once more.
                if file.preparation == .failed {
                    Text("Couldn’t prepare").foregroundStyle(Color.papoDangerText)
                } else if file.needsChange {
                    Text("Over \(attachmentLimit)").foregroundStyle(Color.papoDangerText)
                } else {
                    Text(verbatim: size ?? " ")
                        .accessibilityHidden(true, isEnabled: size == nil)
                }
                if file.options.pictureCut != nil { mark("crop", "Edited") }
                if file.options.kept != nil { mark("cut", "Trimmed") }
                if file.preparation?.file?.isSmaller == true { mark("compress", "Made smaller") }
                if file.options.isSpoiler { mark("eye-off", "Spoiler") }
                if file.options.removesMetadata { mark("shield", "Without metadata") }
            }
            .font(.caption2)
            .foregroundStyle(Color.papoMuted)
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private var size: String? { file.size(with: file.options) }

    private func mark(_ icon: String, _ label: LocalizedStringKey) -> some View {
        Image(icon)
            .resizable()
            .frame(width: 12, height: 12)
            .accessibilityLabel(label)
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
