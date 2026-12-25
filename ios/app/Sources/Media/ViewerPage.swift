//! One picture of the viewer. It shows what there is of it at once, and the sharper the more it is
//! enlarged. A covered one stays covered until the person asks for it here too, because a swipe can
//! lead to it from the next one.

import PapoFFI
import PapoModel
import SwiftUI

struct ViewerPage: View {
    let picture: FfiAttachment
    /// What VoiceOver calls it.
    let name: String
    let isCurrent: Bool
    /// The picture as the row draws it, until there is another.
    let preview: UIImage?
    let account: OpenAccount
    let covers: PictureCovers
    let room: CGSize
    /// What the viewer does about touches. How far the picture is enlarged stays here.
    var answers: ZoomingPicture.Answers

    @Environment(\.displayScale) private var scale
    @State private var isEnlarged = false
    /// The original, as large as there is memory for.
    @State private var sharpest: UIImage?
    /// The image of a GIF whose turn it is.
    @State private var moving: UIImage?

    var body: some View {
        LoadedPicture(requests: requests, account: account) { phase in
            ZStack {
                ZoomingPicture(
                    image: image(phase), name: name, isCurrent: isCurrent, answers: heard)
                note(phase)
            }
        }
        .frame(width: room.width, height: room.height)
        .onChange(of: isCurrent) {
            if !isCurrent { isEnlarged = false }
        }
        .task(id: isLookedAtClosely) {
            sharpest = nil
            if isLookedAtClosely { await sharpen() }
        }
        .task(id: moves) {
            moving = nil
            if moves { await move() }
        }
    }

    private var isCovered: Bool { covers.hide(picture) }

    private var isLookedAtClosely: Bool { isCurrent && isEnlarged && picture.kind == .image }

    private var moves: Bool { isCurrent && !isCovered && picture.kind == .gif }

    private var requests: [Pictures.Request] {
        guard !isCovered else { return [] }
        let box = PictureBox(size: room, fit: .letterbox)
        return account.requests(
            for: picture.pictures(in: box, scale: scale), of: picture.mediaSize, in: box,
            scale: scale)
    }

    private var heard: ZoomingPicture.Answers {
        var answers = answers
        answers.zoomed = { isEnlarged = $0 }
        return answers
    }

    private func image(_ phase: PicturePhase) -> UIImage? {
        if isCovered { return nil }
        if let better = moving ?? sharpest { return better }
        return if case .shown(let image) = phase { image } else { preview }
    }

    @ViewBuilder private func note(_ phase: PicturePhase) -> some View {
        if isCovered {
            words(icon: "eye-off", picture.coverWords, button: "Show media") {
                covers.lift(picture)
            }
        } else if image(phase) == nil {
            if case .failed(let retry) = phase {
                words(icon: "image-off", "Image unavailable", button: "Retry", action: retry)
            } else {
                ProgressView().allowsHitTesting(false)
            }
        }
    }

    /// As in a row, but with room above and below it: a tap there closes the viewer.
    private func words(
        icon: String, _ words: LocalizedStringKey, button: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        PictureNote(icon: icon, words: words, button: button, action: action)
            .frame(height: 200)
            .accessibilityIdentifier("viewer-note")
    }

    private func sharpen() async {
        guard let id = picture.id else { return }
        let data = try? await account.session.pictureData(.attachment(id: id))
        // Kept only here: in the common store it would push out everything that the rows draw.
        let image = await Pictures.decode(
            data, maxPixels: PictureZoom.sharpestSide(of: picture.mediaSize))
        if !Task.isCancelled { sharpest = image }
    }

    private func move() async {
        guard let id = picture.id,
            let data = try? await account.session.pictureData(.attachment(id: id))
        else { return }
        for await image in Pictures.images(of: data) { moving = image }
    }
}

extension FfiAttachment {
    var fileName: String { originalFileName ?? String(localized: "Unnamed") }
}

extension FfiAttachmentKind {
    /// What VoiceOver calls the picture at this place among those of its message.
    func pictureName(at index: Int = 0, of count: Int = 1) -> String {
        if count == 1 {
            return self == .gif ? String(localized: "GIF") : String(localized: "Image")
        }
        return self == .gif
            ? String(localized: "GIF \(index + 1) of \(count)")
            : String(localized: "Image \(index + 1) of \(count)")
    }
}
