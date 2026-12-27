//! How large a film may go: as it is, or made smaller in one of the SDK's ways. What each way does to the
//! film is the SDK's, and `FilmCutting` says what comes of it.

import PapoFFI

public struct FilmSize: Equatable, Sendable {
    public enum Way: CaseIterable, Sendable {
        case original
        /// Its pictures stay as large and as many, and look the same.
        case compact
        /// Fewer pictures a second at first, then whatever else it takes.
        case smaller
        /// Below a size that the person chose.
        case fitting
    }

    /// The film as it is.
    public static let original = FilmSize()

    let choice: FfiSizeChoice
    /// The shorter side in pixels that the person agreed to, where the film does not fit otherwise.
    public var allowedSidePx: UInt32?
    /// Whether at most thirty pictures a second are left, to fit.
    public var lowersFrameRate: Bool

    init(
        _ choice: FfiSizeChoice = .original, allowedSidePx: UInt32? = nil,
        lowersFrameRate: Bool = false
    ) {
        self.choice = choice
        self.allowedSidePx = allowedSidePx
        self.lowersFrameRate = lowersFrameRate
    }

    init(of edit: FfiAttachmentEdit) {
        self.init(
            edit.size, allowedSidePx: edit.allowHeight,
            lowersFrameRate: edit.frameRate == .atMost30)
    }

    public var way: Way {
        switch choice {
        case .original, .unrecognized: .original
        case .automatic: .compact
        case .smaller: .smaller
        case .fitTo: .fitting
        }
    }

    /// The most bytes that may be left of the film. Nil for one that goes as it is.
    public var mostBytes: UInt64? {
        switch choice {
        case .original, .unrecognized: nil
        case .automatic(_, let bytes), .smaller(let bytes), .fitTo(let bytes): bytes
        }
    }

    func apply(to edit: inout FfiAttachmentEdit) {
        edit.size = choice
        edit.allowHeight = allowedSidePx
        edit.frameRate = lowersFrameRate ? .atMost30 : .source
    }
}
