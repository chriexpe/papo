//! What a server's refusal says about the thing that somebody wanted to change.

import PapoFFI

extension FfiOperationError {
    /// It is not there any more: somebody else was faster.
    var saysItIsGone: Bool {
        switch self {
        case .NotFound, .Session(.Request(.problem(status: 404, _))),
            .Session(.Request(.http(status: 404))):
            true
        default: false
        }
    }
}
