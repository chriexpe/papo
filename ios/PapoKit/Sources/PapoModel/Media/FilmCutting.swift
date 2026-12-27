//! What becomes of a film from which a part is cut without encoding it again. The rules are the SDK's.

import Foundation
public import PapoFFI

public struct FilmCutting: Sendable {
    /// Where the film can be cut.
    public let grid: FfiTrimGrid
    private let choices: FfiVideoChoices

    /// Nil for what this device cannot cut, which can also be a sound that is called like a film. `edit` is what is done to it already.
    init?(_ inspection: FfiExportInspection, edit: FfiAttachmentEdit) {
        guard
            let choices = try? FfiVideoChoices(
                inspection: inspection, edit: edit, roomBytes: attachmentLimitBytes()),
            let grid = choices.grid()
        else { return nil }
        // Whether its streams can be copied does not depend on the part.
        let middle = FfiTrimRange(
            startUs: grid.durationUs() / 4, endUs: grid.durationUs() / 4 * 3)
        guard (try? choices.plannable(trim: middle, anonymize: .off)) == true else { return nil }
        (self.choices, self.grid) = (choices, grid)
    }

    /// Where the film begins when this part is kept: a film can begin only at some of its pictures, so
    /// that can be earlier than asked for. Nil when it is not.
    public func earlierStartUs(of kept: FfiTrimRange) -> UInt64? {
        guard kept.startUs > 0,
            case .lossless(let sent, early: true) = try? choices.cutLine(
                trim: kept, anonymize: .off)
        else { return nil }
        return sent.startUs
    }

    /// How large the film gets, as far as that can be told before.
    public func estimatedBytes(of kept: FfiTrimRange?) -> UInt64? {
        switch try? choices.outcome(trim: kept, anonymize: .off) {
        case .estimate(let bytes, _, _), .asItIs(let bytes), .over(let bytes, _): bytes
        default: nil
        }
    }

    public func isPossible(_ kept: FfiTrimRange?) -> Bool {
        (try? choices.plannable(trim: kept, anonymize: .off)) == true
    }
}
