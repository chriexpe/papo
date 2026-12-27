//! What becomes of a film from which a part is cut, or which is made smaller: whether it begins right where
//! it was asked to, which takes encoding it again, or at a picture before that; and how large it gets. The
//! rules are the SDK's.

import Foundation
public import PapoFFI

public struct FilmCutting: Sendable {
    /// Where the film can be cut.
    public let grid: FfiTrimGrid
    /// Whether to begin right at the chosen start. Encoding the film again is what that costs.
    public var isExact = false
    /// Whether all that is not the picture or the sound goes: another film can take fewer kinds of tracks.
    public var removesMetadata = false
    public private(set) var size: FilmSize
    /// Whether the film can be cut without encoding it again.
    public let canBeCopied: Bool

    private let inspection: FfiExportInspection
    /// What its message has left for it.
    private let roomBytes: UInt64

    /// Why a film cannot begin at just any of its pictures, although this device can encode.
    public enum Obstacle: Sendable {
        /// Its colours would not be the same. HDR, above all.
        case colours
        /// It has tracks that would be lost. They may go when the metadata does.
        case tracks
    }

    /// Nil for what this device cannot cut, which can also be a sound that is called like a film.
    init?(_ inspection: FfiExportInspection, size: FilmSize, roomBytes: UInt64) {
        func choices(isExact: Bool) -> FfiVideoChoices? {
            Self.choices(inspection, isExact: isExact, size: .original, roomBytes: roomBytes)
        }
        guard let copied = choices(isExact: false), let encoded = choices(isExact: true),
            let grid = copied.grid()
        else { return nil }
        // Neither depends on the part.
        let middle = FfiTrimRange(
            startUs: grid.durationUs() / 4, endUs: grid.durationUs() / 4 * 3)
        canBeCopied = copied.take(middle, .off)
        guard canBeCopied || encoded.take(middle, .required) else { return nil }
        (self.inspection, self.grid, self.size) = (inspection, grid, size)
        self.roomBytes = roomBytes
    }

    /// Made anew for each question: the SDK's object keeps what is chosen, and a copy of this value would
    /// change along with it.
    private static func choices(
        _ inspection: FfiExportInspection, isExact: Bool, size: FilmSize, roomBytes: UInt64
    ) -> FfiVideoChoices? {
        var edit = defaultAttachmentEdit()
        edit.cut = isExact ? .exact : .lossless
        size.apply(to: &edit)
        return try? FfiVideoChoices(inspection: inspection, edit: edit, roomBytes: roomBytes)
    }

    /// As chosen, or as they would be otherwise.
    private func choices(isExact: Bool? = nil, size: FilmSize? = nil) -> FfiVideoChoices? {
        Self.choices(
            inspection, isExact: isExact ?? self.isExact, size: size ?? self.size,
            roomBytes: roomBytes)
    }

    /// With what was decided about the file.
    public func with(_ options: AttachmentOptions) -> FilmCutting {
        var cutting = self
        // One that cannot be copied has to be encoded in any case.
        cutting.isExact = options.isCutExact || !canBeCopied
        cutting.removesMetadata = options.removesMetadata
        cutting.size = options.size
        return cutting
    }

    private var anonymize: FfiAnonymize { removesMetadata ? .required : .off }

    /// How large the film gets when this part is kept, and what that takes, or why it cannot be.
    public func outcome(_ kept: FfiTrimRange?) -> FfiVideoOutcome? {
        try? choices()?.outcome(trim: kept, anonymize: anonymize)
    }

    /// How large the film gets, as far as that can be told before.
    public func estimatedBytes(of kept: FfiTrimRange?) -> UInt64? {
        switch outcome(kept) {
        case .estimate(let bytes, _, _), .asItIs(let bytes), .over(let bytes, _): bytes
        default: nil
        }
    }

    /// Whether this can be done to the film. Leaving it as it is always can, however large it is.
    public func isPossible(_ kept: FfiTrimRange?) -> Bool {
        (try? choices()?.plannable(trim: kept, anonymize: anonymize)) == true
    }

    /// The same options, without what they rule out: some films have tracks that can only go with the
    /// metadata, and cannot be encoded again before.
    public func possible(_ options: AttachmentOptions) -> AttachmentOptions {
        var cutting = self
        cutting.removesMetadata = options.removesMetadata
        var options = options
        if options.size != .original, !cutting.canEncode(options.kept, to: options.size) {
            options.size = .original
        }
        if canBeCopied, options.isCutExact, !cutting.canEncode(options.kept) {
            options.isCutExact = false
        }
        return options
    }

    /// Whether the film can be encoded again.
    private func canEncode(_ kept: FfiTrimRange?, to size: FilmSize = .original) -> Bool {
        choices(isExact: true, size: size)?.take(kept, anonymize) == true
    }
}

// MARK: - Where it begins

extension FilmCutting {
    /// Whether there is a choice: this part could begin where it was asked to, or before that. What is
    /// chosen can always be taken back. One that is to fit a size begins right there in any case.
    public func offersExact(_ kept: FfiTrimRange?) -> Bool {
        canBeCopied && size.way != .fitting
            && (isExact || wouldBeOtherwise(kept) && canEncode(kept))
    }

    /// Nil where nothing is in the way, or nothing would be different.
    public func obstacle(_ kept: FfiTrimRange?) -> Obstacle? {
        guard size.way != .fitting, wouldBeOtherwise(kept),
            case .refused(let reason) = try? choices(isExact: true, size: .original)?.outcome(
                trim: kept, anonymize: anonymize)
        else { return nil }
        return switch reason {
        case .HighBitDepth, .Chroma: .colours
        case .ExtraStreams: .tracks
        default: nil
        }
    }

    private func wouldBeOtherwise(_ kept: FfiTrimRange?) -> Bool {
        (try? choices(isExact: false)?.offersExact(trim: kept, anonymize: anonymize)) == true
    }

    /// How this part is cut out.
    public func cutLine(of kept: FfiTrimRange) -> FfiCutLine? {
        try? choices()?.cutLine(trim: kept, anonymize: anonymize)
    }

    /// Where the film begins when this part is kept, if that is earlier than asked for.
    public func earlierStartUs(of kept: FfiTrimRange) -> UInt64? {
        guard kept.startUs > 0, case .lossless(let sent, early: true) = cutLine(of: kept)
        else { return nil }
        return sent.startUs
    }
}

// MARK: - How large it gets

extension FilmCutting {
    /// The ways there are to make this film smaller, with the one to leave it as it is. Empty where this
    /// device cannot encode.
    public var ways: [FilmSize.Way] {
        guard let choices = choices(), choices.offersSize() else { return [] }
        return choices.offersFit() ? FilmSize.Way.allCases : [.original]
    }

    /// The sizes that a film can be made to fit, in bytes.
    public var fittingBytes: [UInt64] { choices()?.fitChoices() ?? [] }

    /// How many pictures a second are left of a film with more than thirty, if fewer are enough.
    public var offersLowerFrameRate: Bool { choices()?.lowerFrameRate() != nil }

    /// Chooses a way. The largest size that is offered comes first.
    public mutating func choose(_ way: FilmSize.Way) {
        guard way != size.way else { return }
        switch way {
        case .original: choose(FfiSizeChoice.original)
        // Asked for by hand, so it is tried on any film.
        case .compact: choose(.automatic(onlyIfLarge: false, maxBytes: roomBytes))
        case .smaller: choose(.smaller(maxBytes: roomBytes))
        case .fitting: choose(fittingBytes: fittingBytes.last ?? 0)
        }
    }

    public mutating func choose(fittingBytes bytes: UInt64) { choose(.fitTo(maxBytes: bytes)) }

    private mutating func choose(_ choice: FfiSizeChoice) {
        guard let choices = choices(), (try? choices.chooseSize(size: choice)) != nil else {
            return
        }
        // What was agreed to for another size may not count any more.
        size = FilmSize(
            choices.size(), allowedSidePx: choices.allowHeight(),
            lowersFrameRate: choices.frameRateLowered())
    }

    /// Agrees to a shorter side in pixels, or no longer.
    public mutating func allow(sidePx: UInt32?) { size.allowedSidePx = sidePx }

    public mutating func lowerFrameRate(_ lowers: Bool) { size.lowersFrameRate = lowers }

    /// The size as it is asked of the SDK: no larger than what the message has left.
    public var askedSize: FilmSize {
        let edit = try? choices()?.edit(base: defaultAttachmentEdit(), trim: nil)
        return edit.map(FilmSize.init(of:)) ?? size
    }
}

extension FfiVideoChoices {
    /// Whether the SDK can do this at all, however large the film gets.
    fileprivate func take(_ kept: FfiTrimRange?, _ anonymize: FfiAnonymize) -> Bool {
        switch try? outcome(trim: kept, anonymize: anonymize) {
        case .refused, .unrecognized, nil: false
        default: true
        }
    }
}
