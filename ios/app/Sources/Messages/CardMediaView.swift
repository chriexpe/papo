//! What a card shows beside its words. A tap on a page's picture opens the viewer.

import PapoFFI
import PapoModel
import SwiftUI

struct CardMediaView: View {
    let card: LinkCard
    /// What the card goes by in its message.
    let previewId: String
    let page: URL?
    let account: OpenAccount

    var body: some View {
        switch card.media {
        case .picture:
            MessagePicture(pictures: pictures, isTile: card.hasTile, account: account)
                .overlay(alignment: .topTrailing) {
                    if pictures.count > 1 { place(1) }
                }
        case .album:
            AlbumView(pictures: pictures, account: account)
        case .clip(let clip):
            CardClip(clip: clip, page: page, isTile: card.hasTile, account: account)
        case .video(let poster):
            ProviderVideo(
                poster: poster, previewId: previewId, site: card.site, isTile: card.hasTile,
                account: account)
        case .track(let track):
            ProviderTrack(track: track, previewId: previewId, account: account)
        case nil:
            EmptyView()
        }
    }

    private var pictures: [MessageMedia] { card.pictures.map(MessageMedia.page) }

    /// Says that there are more, which nothing else shows. The picture's own name says it to VoiceOver.
    private func place(_ place: Int) -> some View {
        PictureBadge { Text("\(place) of \(pictures.count)").monospacedDigit() }
            .accessibilityHidden(true)
    }
}

extension LinkCardMedia {
    /// How long it plays, for VoiceOver.
    var spokenLength: String? {
        let seconds: Int? =
            switch self {
            case .video(let poster): poster.lengthSeconds
            case .track(let track): track.lengthSeconds
            case .picture, .album, .clip: nil
            }
        return seconds.map {
            Duration.seconds($0)
                .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        }
    }
}

/// A page's picture that stands for something else, and so is missing without a word.
struct PagePoster: View {
    let picture: FfiCardPicture
    let box: PictureBox
    let account: OpenAccount

    @Environment(\.displayScale) private var scale

    var body: some View {
        LoadedPicture(
            requests: account.requests(for: .page(picture), in: box, scale: scale),
            account: account
        ) { phase in
            if case .shown(let image) = phase { DrawnPicture(image: image, fit: .fill) }
        }
    }
}
