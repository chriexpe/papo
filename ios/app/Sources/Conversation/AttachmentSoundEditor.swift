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
    @State private var trim: MediaTrim
    @State private var times: TypedTimes
    @State private var waveform: FfiWaveform?
    /// The file that the player reads, which goes with this.
    @State private var sound: SoundFile?
    /// Nil until the sound is a file, and for one that this iPhone does not play. That can be cut too.
    @State private var player: TrimPlayer?
    @FocusState private var typing: FfiTrimHandle?

    init(
        file: DraftAttachment, composer: Composer, grid: FfiTrimGrid, cut: Binding<FfiTrimRange?>
    ) {
        self.file = file
        self.composer = composer
        _cut = cut
        let trim = MediaTrim(grid: grid, kept: cut.wrappedValue)
        _trim = State(initialValue: trim)
        _times = State(initialValue: TypedTimes(trim))
    }

    var body: some View {
        EditorPage(title: String(localized: "Trim audio"), save: save) {
            ScrollView {
                VStack(spacing: 24) {
                    TrimStage(trim: trim, touched: touched) {
                        WaveformView(waveform: waveform, tinted: 0...1)
                            .tint(.white.opacity(0.85))
                    }
                    TrimControls(
                        trim: trim, times: times, player: player,
                        estimatedBytes: file.sizeBytes.map(trim.estimatedBytes), typing: $typing
                    )
                    .padding(.horizontal, 24)
                }
                .padding(.vertical, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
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
        self.sound = sound
        player = TrimPlayer(sound.asset, trim: trim)
        guard WaveformSketch.isDrawn(lengthSeconds: length) else { return }
        waveform = try? await sound.waveform(lengthSeconds: length)
    }

    private func touched() {
        player?.pause()
        typing = nil
    }

    private func save() {
        // What is still being typed counts.
        if let typing { times.read(typing) }
        cut = trim.cut
    }
}
