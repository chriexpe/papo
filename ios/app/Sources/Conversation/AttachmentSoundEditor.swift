//! The page on which the start and the end of a sound are cut off before it is sent. The SDK does it when
//! the message is sent, without encoding the sound again.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentSoundEditor: View {
    let file: DraftAttachment
    let composer: Composer
    @Binding var cut: FfiTrimRange?

    @Environment(\.scenePhase) private var phase
    @State private var trim: SoundTrim
    @State private var waveform: FfiWaveform?
    /// Nil until the sound is a file, and for one that this iPhone does not play. That can be cut too.
    @State private var player: TrimPlayer?
    @State private var typedStart = ""
    @State private var typedEnd = ""
    @FocusState private var typing: FfiTrimHandle?

    init(
        file: DraftAttachment, composer: Composer, grid: FfiTrimGrid, cut: Binding<FfiTrimRange?>
    ) {
        self.file = file
        self.composer = composer
        _cut = cut
        _trim = State(initialValue: SoundTrim(grid: grid, kept: cut.wrappedValue))
    }

    var body: some View {
        EditorPage(title: String(localized: "Trim audio"), save: save) {
            ScrollView {
                VStack(spacing: 24) {
                    TrimStage(trim: trim, waveform: waveform) {
                        player?.pause()
                        typing = nil
                    }
                    controls.padding(.horizontal, 24)
                }
                .padding(.vertical, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .onAppear(perform: write)
        .onChange(of: trim.kept) { write() }
        .onChange(of: typing) { before, now in
            if let before { read(before) }
            // A new time takes the place of the old one, which stays as the field's hint.
            if let now { empty(now) }
        }
        .onChange(of: phase) {
            if phase == .background { player?.pause() }
        }
        .task { await open() }
        .onDisappear { player?.close() }
    }

    private func open() async {
        guard let copy = await composer.soundFile(of: file, in: .temporaryDirectory) else { return }
        let sound = SoundFile(copy)
        guard let length = await sound.lengthSeconds(), !Task.isCancelled else { return }
        player = TrimPlayer(sound, trim: trim)
        guard WaveformSketch.isDrawn(lengthSeconds: length) else { return }
        waveform = try? await sound.waveform(lengthSeconds: length)
    }

    private func save() {
        // What is still being typed counts.
        if let typing { read(typing) }
        cut = trim.cut
    }

    // MARK: - Under the sound

    private var controls: some View {
        VStack(spacing: 24) {
            HStack(spacing: 16) {
                playButton
                Text(verbatim: note)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityIdentifier("trim-note")
                Spacer(minLength: 0)
                Button("Reset") { trim.reset() }
                    .disabled(trim.cut == nil)
                    .accessibilityIdentifier("reset-trim")
            }
            HStack(spacing: 12) {
                field("Start", $typedStart, .start, "trim-start-field")
                field("End", $typedEnd, .end, "trim-end-field")
            }
        }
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

    /// How long the sound is and gets, and about how large.
    private var note: String {
        let all = formatTrimTime(us: trim.durationUs)
        guard trim.cut != nil else { return all }
        let lengths = "\(all) → \(formatTrimTime(us: trim.kept.lengthUs))"
        guard let size = file.sizeBytes else { return lengths }
        let bytes = Int64(trim.estimatedBytes(of: size)).formatted(.byteCount(style: .file))
        return "\(lengths) · " + String(localized: "about \(bytes)")
    }

    // MARK: - Typed times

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
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .monospacedDigit()
            .focused($typing, equals: handle)
            .accessibilityIdentifier(identifier)
        }
    }

    /// What is no time goes away again.
    private func read(_ handle: FfiTrimHandle) {
        trim.set(handle, typed: handle == .start ? typedStart : typedEnd)
        write()
    }

    /// But for the field that somebody types in.
    private func write() {
        if typing != .start { typedStart = formatTrimTime(us: trim.kept.startUs) }
        if typing != .end { typedEnd = formatTrimTime(us: trim.kept.endUs) }
    }

    private func empty(_ handle: FfiTrimHandle) {
        if handle == .start { typedStart = "" } else { typedEnd = "" }
    }
}
