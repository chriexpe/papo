//! What a row shows of a video at rest, playing and broken off, whether someone attached it or a page
//! has it.

import SwiftUI

struct PlayDisc: View {
    var body: some View {
        Image("play")
            .foregroundStyle(Color.papoOnTint)
            .frame(width: 56, height: 56)
            .background(.tint, in: .circle)
    }
}

/// Where the video plays, over its picture.
struct PlayingScreen: View {
    let video: PlayingVideo

    var body: some View {
        VideoScreen(video: video)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(video.isPlaying ? "video-playing" : "video-still")
    }
}

/// Fills the room of a video that broke off.
struct PlaybackRetry: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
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
}
