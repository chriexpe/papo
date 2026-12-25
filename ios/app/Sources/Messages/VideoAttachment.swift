//! A video that someone attached. A tap plays it in its place, with Apple's buttons, one of which
//! fills the screen.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI

struct VideoAttachment: View {
    let attachment: FfiAttachment
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.playsVideos) private var playsVideos
    @State private var covers = PictureCovers()
    @State private var opening = FileOpening()

    var body: some View {
        PictureRoom(size: attachment.mediaSize) { _ in
            if covers.hide(attachment) {
                PictureNote(icon: "eye-off", words: attachment.coverWords, button: "Show media") {
                    covers.lift(attachment)
                }
            } else {
                video
            }
        }
        .onDisappear { opening.cancel() }
    }

    @ViewBuilder private var video: some View {
        let isMine = playsVideos && model.video.isAbout(attachment, of: account)
        if !isPlayable || (isMine && model.video.failure == .lasting) {
            wayOut
        } else if isMine, model.video.failure == .passing {
            retry
        } else {
            VideoPoster(
                attachment: attachment, account: account, isWaiting: !isMine, play: play
            )
            .overlay {
                if isMine { screen }
            }
        }
    }

    /// False for a kind of video that iOS knows it cannot play. A file that the server found no kind
    /// for is tried.
    private var isPlayable: Bool {
        guard let type = attachment.mimeType, type.hasPrefix("video/") else { return true }
        return AVURLAsset.isPlayableExtendedMIMEType(type)
    }

    private func play() { model.video.play(attachment, of: account) }

    private var screen: some View {
        VideoScreen(video: model.video)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(model.video.isPlaying ? "video-playing" : "video-still")
    }

    private var retry: some View {
        Button(action: play) {
            VStack(spacing: 4) {
                Image(decorative: "rotate")
                Text("Playback failed. Tap to retry.").font(.subheadline)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Color.papoMuted)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("video-retry")
    }

    /// Quick Look shows the file by its name and can save or share it, for an app that plays it.
    private var wayOut: some View {
        ZStack {
            if opening.isLoading {
                ProgressView()
            } else {
                PictureNote(icon: "file", words: "Couldn’t play this video", button: "Open") {
                    opening.open(.file(attachment), of: account, problems: model.outcomes)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("video-unplayable")
    }
}

/// The first picture, and the button that plays the video, which is there from the start.
private struct VideoPoster: View {
    let attachment: FfiAttachment
    let account: OpenAccount
    /// False while the player lies over it.
    let isWaiting: Bool
    let play: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    @State private var poster: UIImage?

    var body: some View {
        Button(action: play) {
            ZStack {
                if let poster {
                    VideoPicture(image: poster)
                }
                if isWaiting {
                    Image("play")
                        .foregroundStyle(Color.papoOnTint)
                        .frame(width: 56, height: 56)
                        .background(.tint, in: .circle)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play video")
        .accessibilityIdentifier(poster == nil ? "video-room" : "video-poster")
        .accessibilityHidden(!isWaiting)
        // Not beside the player, which would wait for this download. Again once there is a connection.
        .task(id: isWaiting && account.facts.connection == .online) {
            guard isWaiting, poster == nil, let request else { return }
            poster = await model.pictures.poster(
                request, of: attachment, from: account.session)
        }
    }

    /// In the largest size that any row shows, so that a message shown again finds the picture that
    /// its row has. Another one would wait for the player's download.
    private var request: Pictures.Request? {
        attachment.id.map { id in
            let largest = PictureBox(attachment.mediaSize, columnWidth: .infinity)
            return Pictures.Request(
                account: account.id, source: .attachment(id: id), revision: 0,
                maxPixels: largest.longerSide(of: attachment.mediaSize, scale: scale))
        }
    }
}

/// A picture of a video, whole as it plays: its size does not say when a phone was held upright.
struct VideoPicture: View {
    let image: UIImage

    var body: some View { DrawnPicture(image: image, fit: .letterbox).background(.black) }
}

private nonisolated struct PlaysVideosKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False where a message is only shown again, while its own row may be playing.
    nonisolated var playsVideos: Bool {
        get { self[PlaysVideosKey.self] }
        set { self[PlaysVideosKey.self] = newValue }
    }
}
