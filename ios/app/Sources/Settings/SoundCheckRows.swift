//! The rows that test the microphone and the speaker. What a test does is `SoundCheck`'s.

import PapoFFI
import PapoModel
import SwiftUI

struct MicrophoneTestRows: View {
    let check: SoundCheck
    /// Under which level nothing is sent, in dBov.
    let mark: Int8?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsLabel(.microphoneLevel).accessibilityHidden(true)
            LevelMeter(check: check, mark: mark)
        }
        .settingsRow(.microphoneLevel)
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if check.isListening {
                    check.stopListening()
                } else {
                    Task { await check.listen() }
                }
            } label: {
                SettingsLabel(
                    check.isListening
                        ? String(localized: "Stop the test") : Setting.testsMicrophone.name
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityIdentifier("test-microphone")
            if check.problem == .microphoneRefused {
                FeedbackLineView(
                    line: FeedbackLine(
                        text: "Papo can’t use the microphone.", action: .openSettings))
            }
        }
        .settingsRow(.testsMicrophone)
    }
}

/// How loud the microphone is, with the mark under which nothing is sent. The level changes twenty times
/// a second, so nothing but this view reads it.
private struct LevelMeter: View {
    let check: SoundCheck
    let mark: Int8?

    var body: some View {
        let share = check.level.map(VoiceSettings.share) ?? 0
        GeometryReader { track in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.papoMuted.opacity(0.25))
                Capsule()
                    .fill(Color.papoAvailable)
                    .frame(width: track.size.width * share)
                    .animation(.linear(duration: 0.05), value: share)
            }
            .clipShape(.capsule)
            .overlay(alignment: .leading) {
                if let mark {
                    Capsule()
                        .fill(.primary)
                        .frame(width: 2, height: 14)
                        .offset(x: track.size.width * VoiceSettings.share(ofLevel: mark) - 1)
                }
            }
        }
        .frame(height: 8)
        .padding(.vertical, 3)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: Setting.microphoneLevel.name))
        .accessibilityValue(Text(verbatim: spoken(share)))
        .accessibilityHint(Text(verbatim: Setting.microphoneLevel.line ?? ""))
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("microphone-level")
    }

    private func spoken(_ share: Double) -> String {
        check.isListening ? share.formatted(.percent.precision(.fractionLength(0))) : ""
    }
}

struct SpeakerTestRow: View {
    let check: SoundCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                Task { await check.play() }
            } label: {
                SettingsLabel(.testSound)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .disabled(check.isPlaying)
            .accessibilityIdentifier("test-sound")
            if check.problem == .soundFailed {
                FeedbackLineView(line: FeedbackLine(text: "The test sound couldn’t play."))
            }
        }
        .settingsRow(.testSound)
    }
}
