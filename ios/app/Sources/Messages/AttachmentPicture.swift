//! A picture that someone attached. A tap shows it as it was sent, in Apple's Quick Look, where a
//! GIF also moves: in the row it stands still.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentPicture: View {
    let attachment: FfiAttachment
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    @State private var isRevealed = false
    @State private var opening = FileOpening()

    var body: some View {
        PictureRoom(size: attachment.mediaSize) { box in
            if attachment.hiddenUntilRevealed, !isRevealed {
                PictureNote(icon: "eye-off", words: attachment.coverWords, button: "Show media") {
                    isRevealed = true
                }
            } else {
                LoadedPicture(
                    requests: account.requests(
                        for: attachment.pictures(in: box, scale: scale), in: box, scale: scale),
                    account: account
                ) { phase in
                    view(phase, fit: box.fit)
                }
            }
        }
        .onDisappear { opening.cancel() }
    }

    private var kind: LocalizedStringKey { attachment.kind == .gif ? "GIF" : "Image" }

    @ViewBuilder private func view(_ phase: PicturePhase, fit: FfiMediaFit) -> some View {
        switch phase {
        case .loading:
            ProgressView()
        case .shown(let image):
            Button {
                opening.open(attachment, of: account, problems: model.outcomes)
            } label: {
                DrawnPicture(image: image, fit: fit)
                    .overlay(alignment: .bottomLeading) {
                        if attachment.kind == .gif { GifBadge() }
                    }
                    .overlay {
                        if opening.isLoading { OpeningCover() }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(kind)
            .accessibilityIdentifier("message-picture")
        case .failed(let retry):
            PictureNote(
                icon: "image-off", words: "Image unavailable", button: "Retry", action: retry)
        }
    }
}

private struct GifBadge: View {
    var body: some View {
        Text("GIF")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.6), in: .rect(cornerRadius: 6, style: .continuous))
            .padding(8)
    }
}

private struct OpeningCover: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
            ProgressView().tint(.white)
        }
    }
}
