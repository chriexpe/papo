//! What a row of a conversation asks for that only the conversation can do or knows.

import PapoFFI
import PapoModel

struct MessageActions {
    /// Goes to the message that the row answers, by its server ID.
    let openOriginal: (_ messageId: String) -> Void

    /// Sends an unsent message again. The row does not ask first: where `resending` says that it may
    /// then appear twice, whoever gets this does.
    let sendAgain: (_ operation: FfiOperation) -> Void

    /// Deletes an unsent message from this device.
    let discard: (_ operation: FfiOperation) -> Void

    /// What stands where messages are missing. A row that asks is drawn again when that changes.
    let gapNotice: (_ gap: FfiHistoryGap) -> HistoryProgress.GapNotice

    /// Whether a page that is loading that way has a row to see.
    let showsLoading: (_ direction: FfiTimelineDirection) -> Bool

    /// Loads the messages missing at this place again.
    let retryGap: (_ gap: FfiHistoryGap) -> Void
}
