//! One attachment as one account sees it, for what goes on or is remembered beside its rows.

import PapoFFI
import PapoModel

struct AttachmentID: Hashable {
    let account: FfiAccountId
    let attachment: String

    /// Nil for one that the server gives to nobody.
    init?(_ attachment: FfiAttachment, of account: OpenAccount) {
        guard let id = attachment.id else { return nil }
        self.account = account.id
        self.attachment = id
    }
}
