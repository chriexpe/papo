//! What a row of a conversation asks for that only the conversation can do.

import Foundation
import PapoFFI

struct MessageActions {
    /// Goes to the message that the row answers, by its server ID.
    let openOriginal: (_ messageId: String) -> Void

    /// Opens a link from a menu, which has closed by then and cannot say that it did not work.
    let openLink: (_ url: URL) -> Void

    /// Sends an unsent message again. The row does not ask first: where `resending` says that it may
    /// then appear twice, whoever gets this does.
    let sendAgain: (_ operation: FfiOperation) -> Void

    /// Deletes an unsent message from this device.
    let discard: (_ operation: FfiOperation) -> Void

    /// Loads the messages missing at this place again.
    let retryGap: (_ gap: FfiHistoryGap) -> Void
}
