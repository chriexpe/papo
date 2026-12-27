//! What a row of a conversation asks for that only the conversation can do or knows.

import Foundation
import PapoFFI
import PapoModel

struct MessageActions {
    /// What the account may do with a message. Nil for one that the server does not have.
    let allowed: (_ message: MessageRow) -> FfiMessageActions?

    /// Starts to answer a message.
    let reply: (_ message: MessageRow) -> Void

    /// Puts an own message into the field to edit it.
    let edit: (_ message: MessageRow) -> Void

    /// Opens the page on which the cards of an own message are written.
    let editCards: (_ message: MessageRow) -> Void

    /// Goes to the message that the row answers, by its server ID.
    let openOriginal: (_ messageId: String) -> Void

    /// Shows the profile of someone the server knows.
    let openPerson: (_ userId: String) -> Void

    /// Opens a link from a menu, which has closed by then and cannot say that it did not work.
    let openLink: (_ url: URL) -> Void

    /// Which cards of links show less than there is, and all of one.
    var cards: CardReader

    /// Puts videos of a message among the person's photos.
    let saveVideos: (_ videos: [FfiAttachment]) -> Void

    /// Hands files of a message to Apple's sheet, together.
    let share: (_ files: [FfiAttachment]) -> Void

    /// Sends an unsent message again. The row does not ask first: where `resending` says that it may
    /// then appear twice, whoever gets this does.
    let sendAgain: (_ operation: FfiOperation) -> Void

    /// Forgets on this device what did not go: an unsent message, or a change that failed.
    let discard: (_ operation: FfiOperation) -> Void

    /// Asks whether to delete a message for everyone, and deletes it on a yes.
    let delete: (_ message: MessageRow) -> Void

    /// Pins a message for everyone, or takes its pin away.
    let setPinned: (_ isPinned: Bool, _ message: MessageRow) -> Void

    let reactions: ReactionActions

    /// Tries an edit or a deletion that failed again.
    let changeAgain: (_ operation: FfiOperation) -> Void

    /// What stands where messages are missing. A row that asks is drawn again when that changes.
    let gapNotice: (_ gap: FfiHistoryGap) -> HistoryProgress.GapNotice

    /// Whether a page that is loading that way has a row to see.
    let showsLoading: (_ direction: FfiTimelineDirection) -> Bool

    /// Loads the messages missing at this place again.
    let retryGap: (_ gap: FfiHistoryGap) -> Void
}
