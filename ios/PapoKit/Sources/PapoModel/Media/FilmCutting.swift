//! What becomes of a film from which a part is cut: whether it begins right where it was asked to, which
//! takes encoding it again, or at a picture before that. The rules are the SDK's.

import Foundation
public import PapoFFI

public struct FilmCutting: Sendable {
    /// Where the film can be cut.
    public let grid: FfiTrimGrid
    /// Whether to begin right at the chosen start. Encoding the film again is what that costs.
    public var isExact = false
    /// Whether all that is not the picture or the sound goes: another film can take fewer kinds of tracks.
    public var removesMetadata = false
    /// Whether the film can be cut without encoding it again.
    public let canBeCopied: Bool
    private let copied: FfiVideoChoices
    private let encoded: FfiVideoChoices

    /// Why a film cannot begin at just any of its pictures, although this device can encode.
    public enum Obstacle: Sendable {
        /// Its colours would not be the same. HDR, above all.
        case colours
        /// It has tracks that would be lost. They may go when the metadata does.
        case tracks
    }

    /// Nil for what this device cannot cut, which can also be a sound that is called like a film. `edit` is
    /// what is done to it already.
    init?(_ inspection: FfiExportInspection, edit: FfiAttachmentEdit) {
        func choices(exact: Bool) -> FfiVideoChoices? {
            let choices = try? FfiVideoChoices(
                inspection: inspection, edit: edit, roomBytes: attachmentLimitBytes())
            choices?.setCutExactly(exact: exact)
            return choices
        }
        guard let copied = choices(exact: false), let encoded = choices(exact: true),
            let grid = copied.grid()
        else { return nil }
        // Neither depends on the part.
        let middle = FfiTrimRange(
            startUs: grid.durationUs() / 4, endUs: grid.durationUs() / 4 * 3)
        canBeCopied = (try? copied.plannable(trim: middle, anonymize: .off)) == true
        guard canBeCopied || (try? encoded.plannable(trim: middle, anonymize: .required)) == true
        else { return nil }
        (self.copied, self.encoded, self.grid) = (copied, encoded, grid)
    }

    private var choices: FfiVideoChoices { isExact ? encoded : copied }

    private var anonymize: FfiAnonymize { removesMetadata ? .required : .off }

    /// Whether there is a choice: this part could begin where it was asked to, or before that. What is
    /// chosen can always be taken back.
    public func offersExact(_ kept: FfiTrimRange?) -> Bool {
        canBeCopied && (isExact || wouldBeOtherwise(kept) && canBeExact(kept))
    }

    private func canBeExact(_ kept: FfiTrimRange?) -> Bool {
        (try? encoded.plannable(trim: kept, anonymize: anonymize)) == true
    }

    /// The same options, without an exact cut that they rule out: some films have tracks that can only
    /// go with the metadata.
    public func possible(_ options: AttachmentOptions) -> AttachmentOptions {
        var cutting = self
        cutting.removesMetadata = options.removesMetadata
        guard canBeCopied, options.isCutExact, !cutting.canBeExact(options.kept) else {
            return options
        }
        var options = options
        options.isCutExact = false
        return options
    }

    /// Nil where nothing is in the way, or nothing would be different.
    public func obstacle(_ kept: FfiTrimRange?) -> Obstacle? {
        guard wouldBeOtherwise(kept),
            case .refused(let reason) = try? encoded.outcome(trim: kept, anonymize: anonymize)
        else { return nil }
        return switch reason {
        case .HighBitDepth, .Chroma: .colours
        case .ExtraStreams: .tracks
        default: nil
        }
    }

    private func wouldBeOtherwise(_ kept: FfiTrimRange?) -> Bool {
        (try? copied.offersExact(trim: kept, anonymize: anonymize)) == true
    }

    /// Where the film begins when this part is kept, if that is earlier than asked for.
    public func earlierStartUs(of kept: FfiTrimRange) -> UInt64? {
        guard kept.startUs > 0,
            case .lossless(let sent, early: true) = try? choices.cutLine(
                trim: kept, anonymize: anonymize)
        else { return nil }
        return sent.startUs
    }

    /// How large the film gets, as far as that can be told before.
    public func estimatedBytes(of kept: FfiTrimRange?) -> UInt64? {
        switch try? choices.outcome(trim: kept, anonymize: anonymize) {
        case .estimate(let bytes, _, _), .asItIs(let bytes), .over(let bytes, _): bytes
        default: nil
        }
    }

    public func isPossible(_ kept: FfiTrimRange?) -> Bool {
        (try? choices.plannable(trim: kept, anonymize: anonymize)) == true
    }
}
