//! A file that someone attached, or a film or sound, which this version has no player for. Open
//! downloads it and shows it in Apple's Quick Look, from where it can be saved or shared.

import PapoFFI
import PapoModel
import SwiftUI

struct FileCard: View {
    let attachment: FfiAttachment
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var opening = FileOpening()

    var body: some View {
        HStack(spacing: 12) {
            Image(decorative: "file").foregroundStyle(Color.papoMuted)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.subheadline.weight(.medium))
                details.font(.caption).foregroundStyle(Color.papoMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            openButton
        }
        .padding(12)
        .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("message-file")
        .onDisappear { opening.cancel() }
    }

    private var openButton: some View {
        Button {
            opening.open(attachment, of: account, problems: model.outcomes)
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
        .accessibilityLabel("Open \(name)")
        .accessibilityIdentifier("open-file")
    }

    private var name: String {
        attachment.originalFileName ?? String(localized: "Unnamed")
    }

    /// What it is, unless it is an ordinary file; and its size where the server knows it.
    private var details: some View {
        HStack(spacing: 4) {
            if let kind {
                Text(kind)
                if attachment.sizeBytes != nil {
                    Text(verbatim: "·").accessibilityHidden(true)
                }
            }
            if let bytes = attachment.sizeBytes {
                Text(bytes, format: .byteCount(style: .file))
            }
        }
    }

    private var kind: LocalizedStringKey? {
        if attachment.hiddenUntilRevealed { return attachment.coverWords }
        return switch attachment.kind {
        case .video: "Video"
        case .audio: "Audio"
        case .file, .image, .gif: nil
        }
    }
}
