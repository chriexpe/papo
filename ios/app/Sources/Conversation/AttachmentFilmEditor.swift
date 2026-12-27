//! The page on which the start and the end of a film are cut off before it is sent. The SDK does it when
//! the message is sent, without encoding the film again: so it can begin only at some of its pictures,
//! and the page says where it will.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentFilmEditor: View {
    let file: DraftAttachment
    let composer: Composer
    let cutting: FilmCutting
    @Binding var cut: FfiTrimRange?

    @Environment(\.scenePhase) private var phase
    @Environment(\.displayScale) private var scale
    @State private var trim: MediaTrim
    @State private var times: TypedTimes
    /// Pictures from the beginning of the film to its end.
    @State private var strip: [UIImage] = []
    /// What the player reads.
    @State private var stream: StreamedAsset?
    @State private var player: TrimPlayer?
    @FocusState private var typing: FfiTrimHandle?

    private static let stripPictures = 10

    init(
        file: DraftAttachment, composer: Composer, cutting: FilmCutting,
        cut: Binding<FfiTrimRange?>
    ) {
        self.file = file
        self.composer = composer
        self.cutting = cutting
        _cut = cut
        let trim = MediaTrim(grid: cutting.grid, kept: cut.wrappedValue)
        _trim = State(initialValue: trim)
        _times = State(initialValue: TypedTimes(trim))
    }

    var body: some View {
        EditorPage(title: String(localized: "Edit video"), save: canSave ? { save() } : nil) {
            page
        }
        // The picture at the place that a finger is at.
        .onChange(of: trim.playheadUs) { player?.show(trim.playheadUs) }
        .onChange(of: trim.kept.startUs) { player?.show(trim.kept.startUs) }
        .onChange(of: trim.kept.endUs) { player?.show(trim.kept.endUs) }
        .onChange(of: phase) {
            if phase == .background { player?.pause() }
        }
        .task { await drawStrip() }
        .onAppear(perform: open)
        .onDisappear(perform: close)
    }

    // MARK: - Drawing

    private var page: some View {
        VStack(spacing: 0) {
            // The keyboard needs its room.
            if typing == nil { picture }
            TrimStage(trim: trim, earlierStartUs: earlierStartUs, touched: touched) { film }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    TrimControls(
                        trim: trim, times: times, player: player,
                        estimatedBytes: cutting.estimatedBytes(of: trim.cut), typing: $typing)
                    if trim.cut != nil { cutLine }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var picture: some View {
        ZStack {
            if let player { PlayerPicture(player: player.player) }
        }
        .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Video")
        .accessibilityIdentifier("film-picture")
    }

    private var film: some View {
        HStack(spacing: 0) {
            ForEach(Array(strip.enumerated()), id: \.offset) { _, picture in
                Color.clear
                    .overlay { Image(uiImage: picture).resizable().scaledToFill() }
                    .clipped()
            }
            // Those that are still being drawn.
            ForEach(strip.count..<Self.stripPictures, id: \.self) { _ in Color.papoTile }
        }
        .clipShape(.rect(cornerRadius: 4))
    }

    /// Where the film really begins and ends.
    private var cutLine: some View {
        let start = formatTrimTime(us: earlierStartUs ?? trim.kept.startUs)
        let end = formatTrimTime(us: trim.kept.endUs)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Lossless cut · \(start) – \(end)").font(.footnote.monospacedDigit())
            if earlierStartUs != nil {
                Text("starts at the keyframe before your start")
                    .font(.caption)
                    .foregroundStyle(Color.papoMuted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cut-line")
    }

    private var earlierStartUs: UInt64? { cutting.earlierStartUs(of: trim.kept) }

    // MARK: - The film

    private func open() {
        guard player == nil, let film = composer.film(of: file) else { return }
        let stream = StreamedAsset(film, type: .video(fileName: file.name))
        self.stream = stream
        let player = TrimPlayer(stream.asset, trim: trim)
        self.player = player
        player.show(trim.kept.startUs)
    }

    private func close() {
        player?.close()
        stream?.close()
        (player, stream) = (nil, nil)
    }

    private func drawStrip() async {
        guard strip.isEmpty, let film = composer.film(of: file) else { return }
        let pictures = StreamedAsset(film, type: .video(fileName: file.name)).pictures(
            Self.stripPictures, lengthSeconds: trim.playerSeconds(trim.durationUs),
            maxPixels: Int(TrimStage<EmptyView>.contentHeight * scale * 2))
        for await picture in pictures { strip.append(picture) }
    }

    private func touched() {
        player?.pause()
        typing = nil
    }

    private var canSave: Bool { trim.cut == nil || cutting.isPossible(trim.cut) }

    private func save() {
        // What is still being typed counts.
        if let typing { times.read(typing) }
        cut = trim.cut
    }
}
