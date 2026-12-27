//! What stands under a film that is being edited: the ways to make it smaller, and what comes of the one
//! that is chosen. The rules are the SDK's; the words are here.

import PapoFFI
import PapoModel
import SwiftUI

struct FilmSizeControls: View {
    @Binding var cutting: FilmCutting
    /// The part that is left. Nil for all of it.
    let kept: FfiTrimRange?

    var body: some View {
        let outcome = cutting.outcome(kept)
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                ways
                if cutting.size.way == .fitting {
                    Divider()
                    sizes
                    if cutting.offersLowerFrameRate {
                        Divider()
                        frameRate
                    }
                }
                if let sidePx = sideToAllow(outcome) {
                    Divider()
                    lowerSide(sidePx)
                }
            }
            .padding(.horizontal, 16)
            .background(Color.papoField, in: .rect(cornerRadius: 24, style: .continuous))
            if let line = outcome.flatMap(words) {
                Text(verbatim: line.text)
                    .font(.footnote)
                    .foregroundStyle(line.isProblem ? Color.papoDangerText : .papoMuted)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("film-outcome")
            }
        }
    }

    // MARK: - Choices

    private var ways: some View {
        choice(
            "Size", "film-size",
            Binding(get: { cutting.size.way }, set: { cutting.choose($0) }), of: cutting.ways
        ) { way in
            switch way {
            case .original: String(localized: "Original")
            case .compact: String(localized: "Compact, keep quality")
            case .smaller: String(localized: "Compact, smaller file")
            case .fitting: String(localized: "Fit to size")
            }
        }
    }

    private var sizes: some View {
        let offered = cutting.fittingBytes
        // The message may have less room now than when the size was chosen.
        let chosen = min(cutting.size.mostBytes ?? 0, offered.last ?? 0)
        return choice(
            "Up to", "film-most",
            Binding(get: { chosen }, set: { cutting.choose(fittingBytes: $0) }),
            of: offered.contains(chosen) ? offered : (offered + [chosen]).sorted(), name: limit)
    }

    private func choice<Value: Hashable>(
        _ title: LocalizedStringKey, _ identifier: String, _ value: Binding<Value>,
        of choices: [Value], name: @escaping (Value) -> String
    ) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Picker(selection: value) {
                ForEach(choices, id: \.self) { Text(verbatim: name($0)).tag($0) }
            } label: {
                Text(title)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: 52)
    }

    private var frameRate: some View {
        Toggle(
            isOn: Binding(
                get: { cutting.size.lowersFrameRate }, set: { cutting.lowerFrameRate($0) })
        ) {
            SwitchWords(
                name: "Lower the frame rate",
                detail: "At most 30 frames a second, the same motion timing")
        }
        .accessibilityIdentifier("lower-frame-rate")
    }

    /// The shorter side that the film would have to go down to, or was allowed to.
    private func sideToAllow(_ outcome: FfiVideoOutcome?) -> UInt32? {
        if case .needsLowerResolution(_, _, let sidePx) = outcome { return sidePx }
        return cutting.size.allowedSidePx
    }

    private func lowerSide(_ sidePx: UInt32) -> some View {
        Toggle(
            isOn: Binding(
                get: { cutting.size.allowedSidePx == sidePx },
                set: { cutting.allow(sidePx: $0 ? sidePx : nil) })
        ) {
            Text("Send at \(resolution(sidePx))")
        }
        .frame(minHeight: 52)
        .accessibilityIdentifier("lower-resolution")
    }

    // MARK: - Words

    private struct Line {
        let text: String
        var isProblem = false
    }

    private func words(_ outcome: FfiVideoOutcome) -> Line? {
        switch outcome {
        case .over(let bytes, let room):
            Line(
                text: String(
                    localized:
                        "About \(size(bytes)): more than the \(limit(room)) this message has left. Trim it, or fit it to size."
                ), isProblem: true)
        case .smaller(let millihertz?, let room):
            Line(
                text: String(
                    localized:
                        "At \(frames(millihertz)) fps, then quality and resolution as needed, under \(limit(room)). The size is known once compacted."
                ))
        case .smaller(nil, let room):
            Line(
                text: String(
                    localized:
                        "Quality and resolution as needed, under \(limit(room)). The size is known once compacted."
                ))
        case .compactToFit(let room):
            Line(
                text: String(
                    localized:
                        "Compacted to fit \(limit(room)) if it can, at the same resolution and frame rate. The size is known once compacted."
                ))
        case .compact(let bytes):
            Line(
                text: String(
                    localized: "At most \(size(bytes)). The size is known once compacted."))
        case .alreadyEfficient:
            Line(
                text: String(localized: "Already efficient for its resolution: it isn’t compacted.")
            )
        case .cannotCompact:
            Line(
                text: String(
                    localized: "This video can’t be compacted without changing it, so it isn’t."))
        case .estimate(let bytes, let original, _):
            Line(text: String(localized: "About \(size(bytes)), from \(size(original))"))
        case .asItIs(let bytes) where bytes > attachmentLimitBytes():
            words(.over(expectedBytes: bytes, roomBytes: attachmentLimitBytes()))
        case .asItIs(let bytes):
            Line(text: String(localized: "\(size(bytes)), as it is"))
        case .needsLowerResolution(let most, let side, _):
            Line(
                text: String(
                    localized:
                        "\(limit(most)) is not enough for \(resolution(side)) at this length."))
        case .refused(let reason):
            refusal(reason)
        case .unrecognized:
            nil
        }
    }

    private func refusal(_ reason: FfiExportRefusal) -> Line? {
        switch reason {
        case .TooSmall:
            Line(
                text: String(
                    localized: "Too small a size for this length: trim it, or choose more."),
                isProblem: true)
        case .HighBitDepth, .Chroma:
            Line(
                text: String(localized: "Its colours (HDR) would change if it were made smaller."),
                isProblem: true)
        case .ExtraStreams:
            Line(
                text: String(localized: "It can be made smaller once “Remove metadata” is on."),
                isProblem: true)
        // The line of the cut tells these.
        default: nil
        }
    }

    /// A ceiling, which the server counts in powers of two.
    private func limit(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .memory))
    }

    private func size(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .file))
    }

    private func resolution(_ sidePx: UInt32) -> String { "\(sidePx)p" }

    private func frames(_ millihertz: UInt64) -> String {
        (Double(millihertz) / 1_000).formatted(.number.precision(.fractionLength(0...2)))
    }
}
