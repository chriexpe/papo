//! A picture that someone attached, or that a page has whose card shows. A tap shows it in the viewer,
//! where a GIF also moves: in the row it stands still.

import PapoFFI
import PapoModel
import SwiftUI

/// The only one of its message or page, in a room of its own shape.
struct MessagePicture: View {
    let picture: MessageMedia
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var covers = PictureCovers()

    var body: some View {
        PictureRoom(size: picture.size) { box in
            ReceivedPicture(
                picture: picture, name: picture.name(), box: box, covers: covers, account: account
            ) { image, place in
                PictureViewer.show(
                    PictureViewer.Showing(
                        pictures: [picture], first: 0, preview: image, place: place,
                        covers: covers, account: account),
                    model: model)
            }
        }
    }
}

/// What a row shows in the room of a picture: its cover, the picture, or that it cannot be had.
struct ReceivedPicture: View {
    let picture: MessageMedia
    /// What VoiceOver calls it.
    let name: String
    let box: PictureBox
    let covers: PictureCovers
    let account: OpenAccount
    let open: (_ image: UIImage, _ place: ScreenPlace.Mark) -> Void

    @Environment(\.displayScale) private var scale
    @State private var place = ScreenPlace.Mark()

    var body: some View {
        if let covered = covers.covered(picture) {
            PictureNote(icon: "eye-off", words: covered.coverWords, button: "Show media") {
                covers.lift(covered)
            }
        } else {
            LoadedPicture(
                requests: account.requests(for: picture, in: box, scale: scale), account: account
            ) { phase in
                view(phase)
            }
        }
    }

    @ViewBuilder private func view(_ phase: PicturePhase) -> some View {
        switch phase {
        case .loading:
            ProgressView()
        case .shown(let image):
            Button {
                open(image, place)
            } label: {
                DrawnPicture(image: image, fit: box.fit)
                    .background { ScreenPlace(mark: place) }
                    .overlay(alignment: .bottomLeading) {
                        if picture.kind == .gif { GifBadge() }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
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
