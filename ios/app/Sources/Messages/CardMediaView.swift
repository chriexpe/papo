//! What a card shows beside its words. A tap on a page's picture opens the viewer; the picture of a video
//! or track that plays only on its page is a part of the card, which opens that page.

import PapoFFI
import PapoModel
import SwiftUI

struct CardMediaView: View {
    let card: LinkCard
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
            VideoOnPage(poster: poster, site: card.site, isTile: card.hasTile, account: account)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        case .track(let track):
            TrackOnPage(track: track, account: account)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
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

/// The picture of a video that plays only on its page, in the shape of the page's player.
private struct VideoOnPage: View {
    let poster: LinkCardMedia.Poster
    let site: LinkCard.Site
    let isTile: Bool
    let account: OpenAccount

    var body: some View {
        PictureRoom(size: poster.size, isTile: isTile) { box in
            ZStack {
                if let picture = poster.picture {
                    PagePoster(picture: picture, box: box, account: account)
                }
                Image("play")
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(.black.opacity(0.6), in: .circle)
            }
        }
        .overlay(alignment: .topLeading) {
            PictureBadge {
                HStack(spacing: 4) {
                    SiteMark(site: site, side: 14, account: account)
                    Text(verbatim: site.name ?? site.host ?? "")
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let seconds = poster.lengthSeconds {
                PictureBadge {
                    Text(verbatim: SoundClock.length(ofSeconds: seconds)).monospacedDigit()
                }
            }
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

/// A track that plays only on its page.
private struct TrackOnPage: View {
    let track: LinkCardMedia.Track
    let account: OpenAccount

    private static let cover = CGSize(width: 56, height: 56)
    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color.papoTile
                if let cover = track.cover {
                    PagePoster(
                        picture: cover, box: PictureBox(size: Self.cover, fit: .fill),
                        account: account)
                }
            }
            .frame(width: Self.cover.width, height: Self.cover.height)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                if let title = track.title {
                    Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                if let artist = track.artist { CardNote(words: artist) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let seconds = track.lengthSeconds {
                CardNote(words: SoundClock.length(ofSeconds: seconds)).monospacedDigit()
            }
        }
        .padding(8)
        .background(Color.papoSidebar, in: shape)
        .overlay { shape.strokeBorder(Color.papoMuted.opacity(0.25), lineWidth: 1) }
    }
}
