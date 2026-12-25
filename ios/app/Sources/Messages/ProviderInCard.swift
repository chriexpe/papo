//! A video or a track in a card whose provider has a player of its own: what the page shows of it, and
//! after a tap that player in the same place. One that plays only on its page is a part of the card,
//! which opens that page.

import PapoFFI
import PapoModel
import SwiftUI

/// The picture of the video, in the shape of the player.
struct ProviderVideo: View {
    let poster: LinkCardMedia.Poster
    let previewId: String
    let site: LinkCard.Site
    let isTile: Bool
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.messageId) private var messageId
    @Environment(\.playsMedia) private var playsMedia

    var body: some View {
        let mayPlay = playsMedia && poster.player != nil
        let isWaiting = !mayPlay || model.provider.place != place
        PictureRoom(size: poster.size, isTile: isTile) { box in
            button(box, isWaiting: isWaiting)
                .overlay {
                    if !isWaiting { ProviderScreen(provider: model.provider, retry: play) }
                }
        }
        .overlay(alignment: .topLeading) {
            if isWaiting { name }
        }
        .overlay(alignment: .bottomTrailing) {
            if isWaiting, let seconds = poster.lengthSeconds {
                PictureBadge {
                    Text(verbatim: SoundClock.length(ofSeconds: seconds)).monospacedDigit()
                }
                .notTouched()
            }
        }
        .allowsHitTesting(mayPlay)
        .accessibilityHidden(true, isEnabled: !mayPlay)
    }

    private var place: ProviderPlayer.Place {
        ProviderPlayer.Place(messageId: messageId, previewId: previewId)
    }

    private func play() {
        if let player = poster.player { model.provider.play(player, in: place) }
    }

    private func button(_ box: PictureBox, isWaiting: Bool) -> some View {
        Button(action: play) {
            ZStack {
                if let picture = poster.picture {
                    PagePoster(picture: picture, box: box, account: account)
                }
                if isWaiting {
                    Image("play")
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.black.opacity(0.6), in: .circle)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play video")
        .accessibilityIdentifier("provider-video")
        .accessibilityHidden(true, isEnabled: !isWaiting)
    }

    private var name: some View {
        PictureBadge {
            HStack(spacing: 4) {
                SiteMark(site: site, side: 14, account: account)
                Text(verbatim: site.name ?? site.host ?? "")
            }
        }
        .notTouched()
    }
}

/// The track as one bar, of which the button alone plays it.
struct ProviderTrack: View {
    let track: LinkCardMedia.Track
    let previewId: String
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.messageId) private var messageId
    @Environment(\.playsMedia) private var playsMedia

    private static let cover = CGSize(width: 56, height: 56)
    /// As high as every provider's player for one track with its cover.
    private static let playerHeight: CGFloat = 152
    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        if mayPlay, model.provider.place == place {
            ProviderScreen(provider: model.provider, retry: play)
                .frame(height: Self.playerHeight)
                .frame(maxWidth: .infinity)
                .background(Color.papoSidebar)
                .clipShape(shape)
        } else {
            bar.notTouched()
                .overlay(alignment: .trailing) {
                    if mayPlay { playButton.padding(.trailing, 8) }
                }
        }
    }

    private var mayPlay: Bool { playsMedia && track.player != nil }

    private var place: ProviderPlayer.Place {
        ProviderPlayer.Place(messageId: messageId, previewId: previewId)
    }

    private func play() {
        if let player = track.player { model.provider.play(player, in: place) }
    }

    private var bar: some View {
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
            // The button's room.
            if mayPlay { Color.clear.frame(width: 44, height: 44) }
        }
        .padding(8)
        .background(Color.papoSidebar, in: shape)
        .overlay { shape.strokeBorder(Color.papoMuted.opacity(0.25), lineWidth: 1) }
    }

    private var playButton: some View {
        Button(action: play) {
            Image("play")
                .foregroundStyle(Color.papoOnTint)
                .frame(width: 38, height: 38)
                .background(.tint, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play")
        .accessibilityIdentifier("provider-track")
    }
}

extension View {
    /// Lets a tap through to what lies behind it, which also has the words for VoiceOver.
    fileprivate func notTouched() -> some View {
        allowsHitTesting(false).accessibilityHidden(true)
    }
}
