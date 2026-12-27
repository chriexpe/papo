//! What a file of the message being written looks like: its preview, or an icon for what it is.

import PapoFFI
import PapoModel
import SwiftUI

struct AttachmentFace: View {
    let file: DraftAttachment
    let composer: Composer
    /// Those of the file, unless others are being tried out.
    var options: AttachmentOptions?
    /// The longer side in points of the largest picture that is drawn.
    let pictureSide: CGFloat

    @Environment(\.displayScale) private var scale
    @State private var preview: AttachmentPreview?
    /// Once the file is there and was looked into.
    @State private var isKnown = false

    var body: some View {
        ZStack {
            switch preview {
            case .picture(let image):
                DrawnPicture(image: image, fit: .fill)
                    .accessibilityElement()
                    .accessibilityLabel("Image")
            case .film(let image, let lengthSeconds):
                film(image, lengthSeconds.map(keptSeconds))
            case .sound(let waveform, let lengthSeconds):
                sound(waveform, lengthSeconds)
            case nil where isKnown:
                icon.foregroundStyle(Color.papoMuted)
            case nil:
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if case .underWay(let share) = file.preparation { PreparationRing(share: share) }
        }
        .task(id: subject) {
            guard file.isThere else { return }
            let preview = await AttachmentPreview(
                of: file, with: shown, in: composer, maxPixels: Int(pictureSide * scale))
            guard !Task.isCancelled else { return }
            self.preview = preview
            isKnown = true
        }
    }

    /// What another picture is drawn for.
    private struct Subject: Equatable {
        let isThere: Bool
        let pictureCut: PictureCut?
        /// Of a film. A sound looks the same wherever it begins.
        let startUs: UInt64?
    }

    private var subject: Subject {
        Subject(
            isThere: file.isThere, pictureCut: shown.pictureCut,
            startUs: file.kindByName == .video ? shown.kept?.startUs : nil)
    }

    private var shown: AttachmentOptions { options ?? file.options }

    /// How long it is once it is cut.
    private func keptSeconds(_ lengthSeconds: Double) -> Double {
        shown.kept.map { Double($0.lengthUs) / 1_000_000 } ?? lengthSeconds
    }

    /// What is left of a sound that is cut. None of one that goes as it is, which nobody heard yet.
    private func keptShares(_ lengthSeconds: Double) -> ClosedRange<Double> {
        guard let kept = shown.kept, lengthSeconds > 0 else { return 0...0 }
        let shares = [kept.startUs, kept.endUs].map {
            min(Double($0) / 1_000_000 / lengthSeconds, 1)
        }
        return shares[0]...max(shares[0], shares[1])
    }

    private func film(_ image: UIImage, _ lengthSeconds: Double?) -> some View {
        DrawnPicture(image: image, fit: .fill)
            .overlay(alignment: .bottomLeading) {
                if let lengthSeconds {
                    PictureBadge {
                        Text(verbatim: SoundClock.length(ofSeconds: Int(lengthSeconds)))
                            .monospacedDigit()
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel(spoken(String(localized: "Video"), lengthSeconds))
    }

    /// The length stands beside the tile's button and the waveform below both.
    private func sound(_ waveform: FfiWaveform?, _ lengthSeconds: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: SoundClock.length(ofSeconds: Int(keptSeconds(lengthSeconds))))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(Color.papoMuted)
                .frame(maxHeight: .infinity)
            WaveformView(waveform: waveform, tinted: keptShares(lengthSeconds))
                .frame(height: 28)
        }
        .padding(8)
        .accessibilityElement()
        .accessibilityLabel(spoken(String(localized: "Audio"), keptSeconds(lengthSeconds)))
    }

    private func spoken(_ kind: String, _ lengthSeconds: Double?) -> Text {
        let length = lengthSeconds.map(SoundClock.spoken)
        return Text(verbatim: [kind, length].compactMap(\.self).joined(separator: ", "))
    }

    @ViewBuilder private var icon: some View {
        switch file.kindByName {
        case .video: Image("camera").accessibilityLabel("Video")
        case .audio: Image("speaker").accessibilityLabel("Audio")
        case .image, .gif, .file: Image(decorative: "file")
        }
    }
}

extension DraftAttachment {
    /// Whether the SDK has all of it.
    var isThere: Bool {
        if case .ready = state { true } else { false }
    }

    /// In bytes, or in pixels or tenths of a second for a part of it, whose bytes stand beside that once
    /// it is cut out. Nil until the file was fetched.
    func size(with options: AttachmentOptions) -> String? {
        if let area = options.pictureCut?.area { return "\(area.width) × \(area.height)" }
        if let kept = options.kept {
            let length = formatTrimTime(us: kept.lengthUs)
            return preparedBytes(with: options).map { "\(length) · \($0)" } ?? length
        }
        if let prepared = preparedBytes(with: options) { return prepared }
        return sizeBytes.map { Int64(clamping: $0).formatted(.byteCount(style: .file)) }
    }

    /// Nil until these changes are done.
    private func preparedBytes(with options: AttachmentOptions) -> String? {
        guard options.kept == self.options.kept, options.size == self.options.size else {
            return nil
        }
        return preparation?.file.map {
            Int64(clamping: $0.sizeBytes).formatted(.byteCount(style: .file))
        }
    }
}

/// How far the SDK is with a sound or a film, over its preview.
private struct PreparationRing: View {
    let share: Double

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.3), lineWidth: 3)
            Circle()
                .trim(from: 0, to: max(share, 0.04))
                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: share)
        }
        .frame(width: 28, height: 28)
        .padding(6)
        // Readable on any picture.
        .background(.black.opacity(0.65), in: .circle)
        .accessibilityElement()
        .accessibilityLabel("Preparing…")
        .accessibilityValue(Text(share, format: .percent.precision(.fractionLength(0))))
        .accessibilityIdentifier("preparing")
    }
}
