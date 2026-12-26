//! In the field's place while a voice message is recorded: the button that throws it away, how long it
//! is, and how loud it was in the last seconds.

import PapoModel
import SwiftUI

struct RecorderField: View {
    let recorder: VoiceRecorder

    var body: some View {
        let progress = recorder.progress
        HStack(spacing: 10) {
            IconButton("x", "Discard the recording") { recorder.discard() }
                .foregroundStyle(Color.papoMuted)
                .accessibilityIdentifier("discard-recording")
            HStack(spacing: 10) {
                Circle().fill(Color.papoDanger).frame(width: 8, height: 8)
                Text(verbatim: time(of: progress))
                    .font(.subheadline.monospaced())
                    .lineLimit(1)
                    .fixedSize()
                RecordingLevels(levels: progress.levels)
                    .frame(height: 24)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                progress.isFinishing
                    ? "Finishing the recording" : "Recording, \(time(of: progress))"
            )
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("recorder")
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        // The button is as wide as a finger, and its sign stands where the text did.
        .padding(.leading, -10)
        .padding(.trailing, 8)
    }

    private func time(of progress: VoiceRecorder.Progress) -> String {
        SoundClock.length(ofSeconds: Int(progress.milliseconds / 1000))
    }
}

private struct RecordingLevels: View {
    let levels: [Int8]

    var body: some View {
        GeometryReader { room in
            Path { path in
                for frame in RecordingBars(levels, in: room.size).frames {
                    path.addRoundedRect(in: frame, cornerSize: CGSize(width: 1, height: 1))
                }
            }
            .fill(.primary)
        }
    }
}
