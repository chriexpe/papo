//! A video that the server passes on from a page. It plays in the card as an attached one does in its
//! row, over the page's own picture of it.

import PapoFFI
import PapoModel
import SwiftUI

struct CardClip: View {
    let clip: LinkCardMedia.Clip
    let page: URL?
    let isTile: Bool
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.messageId) private var messageId
    @Environment(\.playsMedia) private var playsMedia
    @Environment(\.openURL) private var openURL

    var body: some View {
        let isMine = playsMedia && model.video.isAbout(video, in: messageId)
        PictureRoom(size: clip.size, isTile: isTile) { box in
            if !PlayableVideo.mayPlay(clip.mimeType)
                || (isMine && model.video.failure == .lasting)
            {
                wayOut
            } else if isMine, model.video.failure == .passing {
                PlaybackRetry(action: play)
            } else {
                button(box, isWaiting: !isMine)
                    .overlay {
                        if isMine { PlayingScreen(video: model.video) }
                    }
            }
        }
    }

    private var video: PlayableVideo {
        PlayableVideo(clip.source, mimeType: clip.mimeType, of: account)
    }

    private func play() { model.video.play(video, in: messageId, from: account.session) }

    private func button(_ box: PictureBox, isWaiting: Bool) -> some View {
        Button(action: play) {
            ZStack {
                Color.black
                if let picture = clip.picture {
                    PagePoster(picture: picture, box: box, account: account)
                }
                if isWaiting { PlayDisc() }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play video")
        .accessibilityIdentifier("card-clip")
        .accessibilityHidden(true, isEnabled: !isWaiting)
    }

    /// The page may still play it, in its own way.
    @ViewBuilder private var wayOut: some View {
        if let page {
            PictureNote(
                icon: "image-off", words: "This video can’t play here.", button: "Open in browser"
            ) {
                openURL(page)
            }
        } else {
            Text("This video can’t play here.").font(.subheadline).foregroundStyle(Color.papoMuted)
        }
    }
}
