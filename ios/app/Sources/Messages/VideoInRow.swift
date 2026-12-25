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

/// Where the video plays, over its picture. Apple's player leaves out its button for the whole screen
/// where it is narrow, so there is one here then, which comes and goes like the others.
struct PlayingScreen: View {
    let video: PlayingVideo

    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @State private var isNarrow = false
    @State private var showsButton = true
    @State private var taps = 0

    /// Apple's button is there at 352 points, on iOS 26.5 and 27.2, and not at 314 on iOS 26.5.
    private nonisolated static let leastWidthForApple: CGFloat = 350

    /// The button goes some time after the later of these.
    private struct Moment: Equatable {
        let isPlaying: Bool
        let taps: Int
    }

    var body: some View {
        VideoScreen(video: video) { taps += 1 }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(video.isPlaying ? "video-playing" : "video-still")
            .overlay(alignment: .topLeading) {
                if isNarrow, showsButton || hasVoiceOver {
                    WholeScreenButton(action: video.fillScreen).transition(.opacity)
                }
            }
            .animation(.smooth(duration: 0.25), value: showsButton)
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.width < Self.leastWidthForApple
            } action: { isNarrow in
                self.isNarrow = isNarrow
            }
            .task(id: Moment(isPlaying: video.isPlaying, taps: taps)) {
                showsButton = true
                guard video.isPlaying, (try? await Task.sleep(for: .seconds(3))) != nil else {
                    return
                }
                showsButton = false
            }
    }
}

private struct WholeScreenButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image("fullscreen")
                .frame(width: 36, height: 36)
                .glassEffect(.regular.interactive(), in: .circle)
                .padding(4)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Full screen")
        .accessibilityIdentifier("video-whole-screen")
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
