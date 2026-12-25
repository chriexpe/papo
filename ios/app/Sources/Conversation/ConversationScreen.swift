//! A conversation of one account, for as long as that account is open. It can close under the reader
//! and open again, which starts the page afresh.

import PapoFFI
import PapoModel
import SwiftUI

struct ConversationScreen: View {
    let account: FfiAccountId
    let channelId: String
    /// The one it opens at, or nil for the newest.
    let message: ConversationGoal?

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let account = model.open[account] {
                // An account that signs in again is another one, with another session.
                ConversationPage(account: account, channelId: channelId, message: message)
                    .id(ObjectIdentifier(account))
            } else {
                WithoutAccount(account: account, ground: .papoContent)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}
