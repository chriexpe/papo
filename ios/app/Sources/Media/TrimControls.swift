//! What stands under a sound or a film that is being cut: the button that plays what is kept, how long
//! that is, and both of its times to type.

import PapoFFI
import PapoModel
import SwiftUI

/// The two times as they stand in their fields.
@Observable
final class TypedTimes {
    var start = ""
    var end = ""

    @ObservationIgnored private let trim: MediaTrim

    init(_ trim: MediaTrim) {
        self.trim = trim
        write(but: nil)
    }

    /// What is no time goes away again.
    func read(_ handle: FfiTrimHandle) {
        trim.set(handle, typed: handle == .start ? start : end)
        write(but: nil)
    }

    /// Leaves out the field that somebody types in.
    func write(but typed: FfiTrimHandle?) {
        if typed != .start { start = formatTrimTime(us: trim.kept.startUs) }
        if typed != .end { end = formatTrimTime(us: trim.kept.endUs) }
    }

    func empty(_ handle: FfiTrimHandle) {
        if handle == .start { start = "" } else { end = "" }
    }
}

struct TrimControls: View {
    let trim: MediaTrim
    let times: TypedTimes
    /// Nil until there is something to play, and for what this iPhone does not play.
    let player: TrimPlayer?
    /// About how large it gets. Nil where that is not known.
    let estimatedBytes: UInt64?
    @FocusState.Binding var typing: FfiTrimHandle?

    var body: some View {
        @Bindable var times = times
        VStack(spacing: 24) {
            HStack(spacing: 16) {
                playButton
                Text(verbatim: note)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityIdentifier("trim-note")
                Spacer(minLength: 0)
                Button("Reset", action: reset)
                    .disabled(trim.cut == nil)
                    .accessibilityIdentifier("reset-trim")
            }
            HStack(spacing: 12) {
                field("Start", $times.start, .start, "trim-start-field")
                field("End", $times.end, .end, "trim-end-field")
            }
        }
        .onChange(of: trim.kept) {
            // It plays what was kept before.
            player?.pause()
            times.write(but: typing)
        }
        .onChange(of: typing) { before, now in
            if let before { times.read(before) }
            // A new time takes the place of the old one, which stays as the field's hint.
            if let now { times.empty(now) }
        }
    }

    private func reset() {
        // What is being typed must not count any more.
        if let typing { times.empty(typing) }
        typing = nil
        trim.reset()
    }

    @ViewBuilder private var playButton: some View {
        let isPlaying = player?.isPlaying == true
        Button {
            typing = nil
            if isPlaying { player?.pause() } else { player?.play() }
        } label: {
            Image(isPlaying ? "pause" : "play")
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.tint, in: .circle)
        }
        .buttonStyle(.plain)
        .disabled(player == nil)
        .opacity(player == nil ? 0.4 : 1)
        .accessibilityLabel(isPlaying ? "Pause" : "Play the kept part")
        .accessibilityIdentifier("play-kept")
    }

    /// How long it is and gets, and about how large.
    private var note: String {
        let all = formatTrimTime(us: trim.durationUs)
        guard trim.cut != nil else { return all }
        let lengths = "\(all) → \(formatTrimTime(us: trim.kept.lengthUs))"
        guard let estimatedBytes else { return lengths }
        let bytes = Int64(clamping: estimatedBytes).formatted(.byteCount(style: .file))
        return "\(lengths) · " + String(localized: "about \(bytes)")
    }

    private func field(
        _ name: LocalizedStringKey, _ text: Binding<String>, _ handle: FfiTrimHandle,
        _ identifier: String
    ) -> some View {
        FormField(name: name) {
            typing = handle
        } input: {
            TextField(
                name, text: text, prompt: Text(verbatim: formatTrimTime(us: trim.time(of: handle)))
            )
            .accessibilityLabel(Text(name))
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .monospacedDigit()
            .focused($typing, equals: handle)
            .accessibilityIdentifier(identifier)
        }
    }
}
