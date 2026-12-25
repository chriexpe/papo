//! The player of a sound in its row: a button, the name, and a drawing of the sound to jump in.

import PapoFFI
import PapoModel
import SwiftUI

struct SoundCard: View {
    let sound: FfiAttachment
    let id: AttachmentID
    let lengthSeconds: Double
    let account: OpenAccount

    static let height: CGFloat = 104

    @Environment(AppModel.self) private var model
    @Environment(\.messageId) private var messageId
    @Environment(\.playsMedia) private var playsMedia
    @State private var waveform: FfiWaveform?

    var body: some View {
        HStack(spacing: 12) {
            playButton
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: sound.fileName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    // The card says it.
                    .accessibilityHidden(true)
                SoundTrack(id: id, lengthSeconds: lengthSeconds, waveform: waveform)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: Self.height)
        .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Audio, \(sound.fileName)")
        .accessibilityIdentifier("sound-player")
        // Again once there is a connection, without which the file may not come.
        .task(id: account.facts.connection == .online) {
            guard waveform == nil else { return }
            let files = model.sound.files
            guard playsMedia else {
                // A sound that is only shown again is not worth its file.
                waveform = files.drawnWaveform(of: id)
                return
            }
            waveform = await files.waveform(
                of: sound, lengthSeconds: lengthSeconds, account: account)
        }
    }

    /// Nil while another one plays, or none.
    private var state: SoundPlayer.State? { model.sound.id == id ? model.sound.state : nil }

    private var playButton: some View {
        let isUnderway = state == .playing || state == .loading
        return Button {
            if isUnderway {
                model.sound.pause()
            } else {
                model.sound.play(
                    sound, in: messageId, of: account, problems: model.outcomes)
            }
        } label: {
            ZStack {
                if state == .loading {
                    ProgressView().tint(Color.papoOnTint)
                } else {
                    Image(isUnderway ? "pause" : "play")
                }
            }
            .foregroundStyle(Color.papoOnTint)
            .frame(width: 48, height: 48)
            .background(.tint, in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isUnderway ? "Pause" : "Play")
        .accessibilityIdentifier(state == .playing ? "pause-sound" : "play-sound")
    }
}

/// What moves while the sound plays.
private struct SoundTrack: View {
    let id: AttachmentID
    let lengthSeconds: Double
    let waveform: FfiWaveform?

    @Environment(AppModel.self) private var model
    /// Where a finger is that has not let go yet.
    @State private var finger: SoundClock?

    var body: some View {
        VStack(spacing: 2) {
            WaveformView(waveform: waveform, share: shown.share)
                .frame(height: 48)
                .overlay {
                    ShareSlider { share, isLast in
                        finger = isLast ? nil : share.map(shown.moved(toShare:))
                        if isLast, let share { jump(to: shown.moved(toShare: share)) }
                    }
                }
            HStack {
                Text(verbatim: shown.place())
                Spacer()
                Text(verbatim: shown.length())
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(Color.papoMuted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue("\(spoken(shown.placeSeconds)) of \(spoken(lengthSeconds))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: jump(to: shown.moved(bySeconds: 5))
            case .decrement: jump(to: shown.moved(bySeconds: -5))
            @unknown default: break
            }
        }
        .accessibilityIdentifier("sound-place")
    }

    private var shown: SoundClock {
        finger
            ?? SoundClock(
                placeSeconds: model.sound.places[id] ?? 0, lengthSeconds: lengthSeconds)
    }

    private func jump(to clock: SoundClock) { model.sound.jump(to: clock.placeSeconds, in: id) }

    private func spoken(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
